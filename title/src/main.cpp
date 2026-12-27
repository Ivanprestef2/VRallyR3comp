#include "game_entry.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>

#include "gba_bus.h"       // gba::g_rom_read32_override
#include "host_capture.h"  // capture::request_screenshot
#include "host_overlay.h"  // HostOverlay for the trophy toast
#include "gba_ppu.h"       // gba::g_ws_obj_attr_y_provider(_native), host bitmap
#include "mod_function_hooks.h" // gba_mod_register_function_entry_plugin
#include "player_config.h" // player_config_directory / player_config_file
#include "runtime_arm.h"   // g_runtime_thumb_alu_imm_override
#include "runtime_bus_bridge.h" // gbarecomp::active_bus
#if __has_include("recomp_runtime_ui.h")
#include "recomp_runtime_ui.h" // RecompRuntimeUiItem for ui_extra_items
#define VRALLY_HAVE_RUNTIME_UI 1
#endif

namespace {

// ---------------------------------------------------------------------------
// Fix9: anamorphic widescreen 16:9 (experimental, default OFF).
//
// The guest V3D engine software-rasterizes a 240x160 Mode 4 bitmap with a
// 128px focal length on both axes: screen = centre - 128 * (x|y) / z, via
// the reciprocal table at ROM 0x080A1718 (value = 2^30 / z, index z>>2).
// Scaling every table entry by k = 108/128 widens the horizontal FOV
// (half-angle 43.2deg -> 48.0deg) and shrinks the projected image by k on
// both axes; presentation then fills the drawable width at uniform scale
// and crops the top 25 rows (240x135 visible = 16:9, bottom-aligned so the
// HUD and car stay put), which magnifies by exactly 1/k. Objects keep their
// on-screen size, the extra width is real geometry, and the vertical view
// shifts down (more road, less sky). The horizontal clip coefficient must
// follow: 93 -> 79 (mvn #92 -> #78), declared as [[alu_immediate_override]]
// sites in game.toml. Rasterizer, stride, painter queue and saves are
// untouched.
//
// The option is inert outside the race: the overrides only touch the V3D
// clip immediates and the reciprocal table, and the presentation crop is
// gated on recent V3D activity (the clip/projection callbacks firing),
// because menus use the same Mode 4 + BG2 + OBJ display mode as the race
// (DISPCNT 0x1444 vs 0x1454) and must never be cropped. With the option off
// neither callback is installed, so the guest runs byte-identically and no
// fast path is disabled.
//
// The crop alone hid the top HUD. The HUD is OBJ, not bitmap; an OAM
// dump in race (frame 5640) shows it in OBJ18-25 (BEST TIME/TIME y=6,
// POS y=30, damage column y=28/60) plus direction arrow OBJ36 (y=32).
// While the crop is active the presentation Y provider shifts those
// slots down by exactly the crop height, so the HUD keeps its native
// position inside the 240x135 visible band, undeformed, and guest
// OAM/saves are untouched. The crop is gated on the race signature
// (see race_scene_active), so menus/pause stay faithful 3:2.
// ---------------------------------------------------------------------------

constexpr std::uint32_t kRecipTableBegin = 0x080A1718u;
constexpr std::uint32_t kRecipTableEnd = 0x080A7B18u; // 6400 entries, z<25600
constexpr int kCropTopRows = 25;                      // 160 - 240*9/16
constexpr const char* kWideUiKey = "display.widescreen_16_9";
constexpr const char* kArrowsUiKey = "display.direction_arrows";
constexpr const char* kTexSmoothUiKey = "display.texture_smoothing";
// Direction arrow row inside the visible widescreen band (guest rows
// 25..159): authored chase y=32 sat mid-screen and got in the way of
// the road in both views, so it is pinned near the top HUD line,
// centred between BEST TIME and the timer, clear of POS (y=30).
constexpr int kArrowWideRow = 14;

bool g_wide_enabled = false;    // effective toggle (config.ini / env)
bool g_wide_env_forced = false; // VRALLY_WIDE set: wins over config.ini
bool g_arrows_enabled = true;   // direction arrows (config.ini / env)
bool g_arrows_env_forced = false;
int g_tex_smooth = 0;           // 0 off, 1 bilinear, 2 soft (config.ini / env)
bool g_tex_smooth_env_forced = false;
std::string g_config_path;      // config.ini next to the player profile

// V3D activity tracking for the presentation-crop scene gate. Frame numbers
// come from ExtendedViewFrameInfo; the callbacks stamp the current frame.
std::uint64_t g_frame = 0;
std::uint64_t g_last_v3d_frame = 0;
bool g_v3d_seen = false;
bool g_crop_active = false; // last state logged (transition log only)

void note_v3d_activity() {
    g_v3d_seen = true;
    g_last_v3d_frame = g_frame;
}

// Race-scene signature, sampled once per frame from guest IO/OAM.
// V3D activity alone does NOT mean "race": the menus render 3D objects
// with the same engine (rotating mode sign, stage map, helmet), and
// gating the crop on V3D activity alone cropped those menus (verified
// by capture: V-Rally Mode logo and Stage Information header cut).
// Empirically (VRALLY_WIDE_DEBUG=1 sweep, boot -> menus -> race):
// menus/boot have BG2CNT=0x0040, BLDCNT=0x00F4 and OBJ18 parked
// (attr0=0x00F8); the race has BG2CNT=0x0000, BLDCNT=0x2440 and the
// priority-1 sky OBJ18+ active. Require the race signature, recently.
std::uint64_t g_last_race_frame = 0;
bool g_race_seen = false;

void update_race_signature() {
    auto* bus = gbarecomp::active_bus();
    if (!bus) return;
    const std::uint8_t* oam = bus->oam_ptr();
    const unsigned obj18_attr0 = oam[18 * 8] | (oam[18 * 8 + 1] << 8);
    // Race HUD OBJ18: parked at y=0xF8 in menus, on-screen in race.
    const bool sky_obj_active = (obj18_attr0 & 0xFFu) < 160u;
    if (bus->read16(0x0400000Cu) == 0x0000u &&      // BG2CNT
        (bus->read16(0x04000050u) & 0x00C0u) == 0x0040u &&  // BLDCNT alpha
        sky_obj_active) {
        g_race_seen = true;
        g_last_race_frame = g_frame;
    }
}

bool race_scene_active() {
    // Hysteresis: the V3D engine only rasterizes every ~3 PPU frames, so
    // a 2-frame gate can drop the crop (and the HUD shift) for a single
    // frame between race updates -- visible as flickering bars/HUD.
    // 8 frames (~134 ms) bridges race cadence jitter while menus/pause
    // still return to the faithful 3:2 view almost immediately.
    return g_v3d_seen && g_frame - g_last_v3d_frame <= 8 &&
           g_race_seen && g_frame - g_last_race_frame <= 8;
}

bool wide_scene_active() {
    return g_wide_enabled && race_scene_active();
}

// Latched presentation state for the crop + HUD shift. The 8-frame race
// hysteresis can expire during a long V3D update on real hardware
// (heavy scene, FPS dip), toggling the crop and the +25 HUD shift off
// and on -- the direction arrow visibly jumps up/down. Once the race
// scene is confirmed, hold the presentation state until the race
// signature has been absent for 30 frames (pause/menus still return to
// faithful 3:2, half a second later) or widescreen is switched off.
bool g_wide_latched = false;
std::uint64_t g_wide_latch_frame = 0;

bool wide_presentation_active() {
    if (!g_wide_enabled) {
        g_wide_latched = false;
        return false;
    }
    if (race_scene_active()) {
        if (!g_wide_latched)
            std::fprintf(stderr, "[vrally3] wide latch on frame=%llu\n",
                         static_cast<unsigned long long>(g_frame));
        g_wide_latched = true;
        g_wide_latch_frame = g_frame;
    } else if (g_wide_latched && g_frame - g_wide_latch_frame > 30) {
        std::fprintf(stderr,
                     "[vrally3] wide latch off frame=%llu last=%llu\n",
                     static_cast<unsigned long long>(g_frame),
                     static_cast<unsigned long long>(g_wide_latch_frame));
        g_wide_latched = false;
    }
    return g_wide_latched;
}

// [[alu_immediate_override]] sites: horizontal clip coefficient 93 -> 79.
int wide_alu_imm_override(std::uint32_t pc, std::uint32_t original,
                          std::uint32_t* out) {
    switch (pc) {
        case 0x03002138u: // A outcode      mov r6,#93
        case 0x03002BB0u: // A clip stage   mov r12,#93
        case 0x0300525Cu: // B outcode      mov r6,#93
        case 0x03005B58u: // B clip stage   mov r12,#93
            if (original != 93u) return 0;
            *out = 79u;
            break;
        case 0x03002F94u: // A clip plane   mvn r12,#92  (-93)
        case 0x03005F38u: // B clip plane   mvn r12,#92  (-93)
            if (original != 92u) return 0;
            *out = 78u; // -79
            break;
        // Vertical companion: 68/109 would cap screenY at row 147 and
        // leave a backdrop band at the bottom of the crop; 81/109
        // (~80/108) extends the frustum to the full 160 rows.
        case 0x03002140u: // A outcode      mov r8,#68
        case 0x030029ECu: // A clip stage   mov lr,#68
        case 0x03002DD0u: // A clip plane   mov lr,#68
        case 0x03005264u: // B outcode      mov r8,#68
        case 0x03005994u: // B clip stage   mov lr,#68
        case 0x03005D74u: // B clip plane   mov lr,#68
            if (original != 68u) return 0;
            *out = 81u;
            break;
        default:
            return 0;
    }
    note_v3d_activity();
    return 1;
}

// Reciprocal table scaled by k = 108/128: focal 128px -> 108px, both axes
// (the same table feeds screenX and screenY, billboards and particles).
int wide_rom_read32_override(std::uint32_t address, std::uint32_t original,
                             std::uint32_t* out) {
    if (address < kRecipTableBegin || address >= kRecipTableEnd ||
        (address & 3u) != 0)
        return 0;
    *out = static_cast<std::uint32_t>(
        (static_cast<std::uint64_t>(original) * 108u) / 128u);
    note_v3d_activity();
    return 1;
}

// HUD relocation: while the anamorphic crop is active, shift the top
// HUD sprites down by the crop height so TIME/POS/damage/arrow stay
// fully visible at their native offset inside the visible band.
// Empirically (OAM dump in race, frame 5640) the top HUD lives in
// OBJ18-25 (BEST TIME/TIME y=6, POS y=30, damage column y=28/60) plus
// the direction arrow OBJ36 (y=32) -- NOT OBJ0-4 as an earlier version
// assumed, which left the top HUD cropped (verified by capture).
// Presentation only: guest OAM is never modified, and with the crop
// inactive (menus, pause, garage, option off) this returns 0.
int wide_hud_obj_y_provider(int /*index*/, std::uint16_t attr0,
                            std::uint16_t attr1,
                            std::uint16_t attr2, int* out_y) {
    const bool wide_active = wide_presentation_active();
    if (attr0 & 0x0100u) return 0;             // affine: not HUD
    int sy = attr0 & 0xFFu;
    if (sy >= 160) sy -= 256;
    if (sy < -64 || sy >= 96) return 0;        // top HUD/backdrop band
    // Identify the top HUD by signature, never by OAM slot: the slots
    // multiplex with the view. In chase the HUD is OBJ18-25 and the
    // arrow OBJ36; in cockpit the HUD starts at OBJ17, the broken-glass
    // overlay (64x32, x=151, y=64, palette 9) lands in OBJ25 and the
    // arrow in OBJ26 at y=16 instead of y=32 (OAM dumps, frame 5700).
    // Slot-based shifting therefore cropped the cockpit timer, left
    // the cockpit arrow in the cropped band (it jumped up/down when
    // switching views) and dragged the broken glass 25 rows down over
    // the dashboard. Signatures below are the authored HUD pieces:
    // BEST TIME / TIME (32x8 at y=6), POS (16x8 at y=30), the damage
    // column (8x32 at x=215) and the direction arrow (16x16 at x=112).
    const int sx = (attr1 & 0x1FFu) >= 256 ? int(attr1 & 0x1FFu) - 512
                                           : int(attr1 & 0x1FFu);
    const unsigned shape = attr0 >> 14;
    const unsigned size = attr1 >> 14;
    const unsigned mode = (attr0 >> 10) & 3u;
    const unsigned prio = (attr2 >> 10) & 3u;
    const unsigned pal = attr2 >> 12;
    // Backdrop mountains (palette 4, priority 1, opaque): the focal
    // shrink moves the bitmap terrain toward the centre row while the
    // authored backdrop stays put, opening a pale sky-tone band between
    // the backdrop silhouette and the terrain in the middle of the
    // frame. Nudge the mountain pieces down to close it.
    const unsigned tile = attr2 & 0x3FFu;
    // Direction arrow first: it is handled in both aspect ratios so
    // the Display toggle can hide it in 3:2 too, while every other
    // relocation below stays widescreen-only.
    const bool arrow = sx == 112 && shape == 0 && size == 1 && pal == 5 &&
                       mode == 0 && prio == 0 && sy >= 8 && sy <= 48;
    if (arrow) {
        if (!g_arrows_enabled) {
            *out_y = 176; // fully below the 160-row frame: hidden,
            return 2;     // guest priority/blend kept, nothing drawn
        }
        if (!wide_active) return 0; // 3:2: authored row, faithful
        // One fixed row near the top in both views (authored y=32
        // chase, y=16 cockpit): switching view does not move it and
        // it no longer sits over the road.
        *out_y = kArrowWideRow + kCropTopRows;
        return 1;
    }
    if (!wide_active) return 0;
    if (prio == 1 && ((mode == 1 && pal == 3 && tile >= 512 && tile < 652) ||
                      (mode == 0 && pal == 4 && tile >= 640 && tile < 800))) {
        *out_y = sy + 8;
        return 2; // relocate only: keep guest priority/blend
    }
    if (mode != 0 || prio != 0) return 0;      // HUD is opaque, front
    const bool hud =
        (sy == 6 && shape == 1 && size == 2 && (pal == 5 || pal == 8) &&
         (sx == 7 || sx == 39 || sx == 167 || sx == 199)) ||
        (sy == 30 && shape == 1 && size == 1 && pal == 5 &&
         (sx == 7 || sx == 39)) ||
        (sx == 215 && shape == 2 && size == 2 && pal == 8 &&
         (sy == 28 || sy == 60));
    if (!hud) return 0;
    *out_y = sy + kCropTopRows;
    return 1;
}

// Install/uninstall the callbacks to match the toggle. The runtime nulls
// them at run_game() start, so this runs from extended_view_frame (first
// publish happens before guest execution, then once per frame) and from
// the menu toggle. Leaving them uninstalled while off keeps every fast
// path (native regions, session memory, idle elision) available.
void apply_wide_hooks() {
    g_runtime_thumb_alu_imm_override =
        g_wide_enabled ? &wide_alu_imm_override : nullptr;
    gba::g_rom_read32_override =
        g_wide_enabled ? &wide_rom_read32_override : nullptr;
    // The Y provider also serves the direction-arrow toggle, which
    // must work in faithful 3:2 as well; with arrows on and
    // widescreen off it stays uninstalled and the guest is untouched.
    const bool provider = g_wide_enabled || !g_arrows_enabled;
    gba::g_ws_obj_attr_y_provider =
        provider ? &wide_hud_obj_y_provider : nullptr;
    gba::g_ws_obj_attr_y_provider_native = provider ? 1 : 0;
}

// --- config.ini persistence: [VRally3] widescreen_16_9 = 0|1 -------------
// Own section on purpose: the launcher rewrites [Launcher] wholesale and
// drops unknown keys there, but preserves other sections.

bool load_wide_config() {
    if (g_config_path.empty()) return false;
    std::ifstream input(g_config_path);
    std::string line;
    bool in_section = false;
    while (std::getline(input, line)) {
        const auto start = line.find_first_not_of(" \t");
        if (start == std::string::npos) continue;
        if (line[start] == '[') {
            in_section = line.compare(start, 9, "[VRally3]") == 0;
            continue;
        }
        if (!in_section) continue;
        const auto eq = line.find('=', start);
        if (eq == std::string::npos) continue;
        const auto key_end = line.find_last_not_of(" \t", eq - 1);
        if (line.substr(start, key_end - start + 1) != "widescreen_16_9")
            continue;
        return std::atoi(line.c_str() + eq + 1) != 0;
    }
    return false;
}

void save_wide_config(bool enabled) {
    if (g_config_path.empty()) return;
    std::vector<std::string> lines;
    {
        std::ifstream input(g_config_path);
        std::string line;
        bool in_section = false;
        while (std::getline(input, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            const auto start = line.find_first_not_of(" \t");
            if (start != std::string::npos && line[start] == '[')
                in_section = line.compare(start, 9, "[VRally3]") == 0;
            if (in_section && start != std::string::npos &&
                line[start] != '[') {
                const auto eq = line.find('=', start);
                if (eq != std::string::npos) {
                    const auto key_end = line.find_last_not_of(" \t", eq - 1);
                    if (line.substr(start, key_end - start + 1) ==
                        "widescreen_16_9")
                        continue; // rewritten below
                }
            }
            lines.push_back(line);
        }
    }
    std::ofstream output(g_config_path, std::ios::trunc);
    if (!output) return;
    bool inserted = false;
    for (const auto& kept : lines) {
        output << kept << '\n';
        const auto start = kept.find_first_not_of(" \t");
        if (!inserted && start != std::string::npos &&
            kept.compare(start, 9, "[VRally3]") == 0) {
            output << "widescreen_16_9 = " << (enabled ? 1 : 0) << '\n';
            inserted = true;
        }
    }
    if (!inserted)
        output << "\n[VRally3]\nwidescreen_16_9 = " << (enabled ? 1 : 0)
               << '\n';
}

// --- config.ini persistence: [VRally3] direction_arrows = 0|1 -------------
// Default on (authored behaviour); off hides only the direction arrow
// sprite, in widescreen and 3:2, first and third person.

bool load_arrows_config() {
    if (g_config_path.empty()) return true;
    std::ifstream input(g_config_path);
    std::string line;
    bool in_section = false;
    while (std::getline(input, line)) {
        const auto start = line.find_first_not_of(" \t");
        if (start == std::string::npos) continue;
        if (line[start] == '[') {
            in_section = line.compare(start, 9, "[VRally3]") == 0;
            continue;
        }
        if (!in_section) continue;
        const auto eq = line.find('=', start);
        if (eq == std::string::npos) continue;
        const auto key_end = line.find_last_not_of(" \t", eq - 1);
        if (line.substr(start, key_end - start + 1) != "direction_arrows")
            continue;
        return std::atoi(line.c_str() + eq + 1) != 0;
    }
    return true;
}

void save_arrows_config(bool enabled) {
    if (g_config_path.empty()) return;
    std::vector<std::string> lines;
    {
        std::ifstream input(g_config_path);
        std::string line;
        bool in_section = false;
        while (std::getline(input, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            const auto start = line.find_first_not_of(" \t");
            if (start != std::string::npos && line[start] == '[')
                in_section = line.compare(start, 9, "[VRally3]") == 0;
            if (in_section && start != std::string::npos &&
                line[start] != '[') {
                const auto eq = line.find('=', start);
                if (eq != std::string::npos) {
                    const auto key_end = line.find_last_not_of(" \t", eq - 1);
                    if (line.substr(start, key_end - start + 1) ==
                        "direction_arrows")
                        continue; // rewritten below
                }
            }
            lines.push_back(line);
        }
    }
    std::ofstream output(g_config_path, std::ios::trunc);
    if (!output) return;
    bool inserted = false;
    for (const auto& kept : lines) {
        output << kept << '\n';
        const auto start = kept.find_first_not_of(" \t");
        if (!inserted && start != std::string::npos &&
            kept.compare(start, 9, "[VRally3]") == 0) {
            output << "direction_arrows = " << (enabled ? 1 : 0) << '\n';
            inserted = true;
        }
    }
    if (!inserted)
        output << "\n[VRally3]\ndirection_arrows = " << (enabled ? 1 : 0)
               << '\n';
}

// --- config.ini persistence: generic [VRally3] integer keys ---------------
// Used by texture_smoothing. Same section rules as
// the toggles above (the launcher preserves unknown sections).

int load_int_config(const char* wanted, int fallback) {
    if (g_config_path.empty()) return fallback;
    std::ifstream input(g_config_path);
    std::string line;
    bool in_section = false;
    while (std::getline(input, line)) {
        const auto start = line.find_first_not_of(" \t");
        if (start == std::string::npos) continue;
        if (line[start] == '[') {
            in_section = line.compare(start, 9, "[VRally3]") == 0;
            continue;
        }
        if (!in_section) continue;
        const auto eq = line.find('=', start);
        if (eq == std::string::npos) continue;
        const auto key_end = line.find_last_not_of(" \t", eq - 1);
        if (line.substr(start, key_end - start + 1) != wanted) continue;
        return std::atoi(line.c_str() + eq + 1);
    }
    return fallback;
}

void save_int_config(const char* wanted, int value) {
    if (g_config_path.empty()) return;
    std::vector<std::string> lines;
    {
        std::ifstream input(g_config_path);
        std::string line;
        bool in_section = false;
        while (std::getline(input, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            const auto start = line.find_first_not_of(" \t");
            if (start != std::string::npos && line[start] == '[')
                in_section = line.compare(start, 9, "[VRally3]") == 0;
            if (in_section && start != std::string::npos &&
                line[start] != '[') {
                const auto eq = line.find('=', start);
                if (eq != std::string::npos) {
                    const auto key_end = line.find_last_not_of(" \t", eq - 1);
                    if (line.substr(start, key_end - start + 1) == wanted)
                        continue; // rewritten below
                }
            }
            lines.push_back(line);
        }
    }
    std::ofstream output(g_config_path, std::ios::trunc);
    if (!output) return;
    bool inserted = false;
    for (const auto& kept : lines) {
        output << kept << '\n';
        const auto start = kept.find_first_not_of(" \t");
        if (!inserted && start != std::string::npos &&
            kept.compare(start, 9, "[VRally3]") == 0) {
            output << wanted << " = " << value << '\n';
            inserted = true;
        }
    }
    if (!inserted)
        output << "\n[VRally3]\n" << wanted << " = " << value << '\n';
}

// --- Local trophies (no server, config.ini [VRally3], same on all OS) -----
// Detectable milestones only, from the race-scene signature: first race,
// finishing a race (long race session that ends back in menus/results),
// 10 minutes total driving, and taking a screenshot. Winning a rally/
// championship, licences and Time Trial/Cross wins are NOT reliably
// distinguishable from host-side signatures, so they are not claimed.
struct Trophy { const char* key; const char* name; };
constexpr Trophy kTrophies[] = {
    {"trophy_first_race", "First race"},
    {"trophy_finish_race", "Finish a race"},
    {"trophy_endurance", "10 minutes driving"},
    {"trophy_screenshot", "Photo finish (screenshot)"},
};
bool g_trophy[4] = {false, false, false, false};
bool g_trophies_loaded = false;
std::uint64_t g_race_frames_total = 0;
std::uint64_t g_race_session_frames = 0;
std::uint64_t g_race_inactive_frames = 0;
std::string g_trophy_toast;
std::uint64_t g_trophy_toast_until_frame = 0;

void trophies_load() {
    if (g_trophies_loaded || g_config_path.empty()) return;
    g_trophies_loaded = true;
    for (int i = 0; i < 4; ++i)
        g_trophy[i] = load_int_config(kTrophies[i].key, 0) != 0;
    g_race_frames_total =
        std::uint64_t(load_int_config("race_frames_total", 0));
}
void trophy_unlock(int i) {
    trophies_load();
    if (g_trophy[i]) return;
    g_trophy[i] = true;
    save_int_config(kTrophies[i].key, 1);
    g_trophy_toast = std::string("Trophy unlocked: ") + kTrophies[i].name;
    g_trophy_toast_until_frame = g_frame + 300;
    std::fprintf(stderr, "[vrally3] trophy unlocked: %s\n", kTrophies[i].name);
}
void trophies_frame() {
    trophies_load();
    const bool race_active =
        g_race_seen && g_frame - g_last_race_frame < 120;
    if (race_active) {
        ++g_race_session_frames;
        ++g_race_frames_total;
        g_race_inactive_frames = 0;
        if (g_race_session_frames == 600) trophy_unlock(0);
        if (g_race_frames_total == 36000) {
            trophy_unlock(2);
            save_int_config("race_frames_total", int(g_race_frames_total));
        }
        if (g_race_frames_total % 3600 == 0)
            save_int_config("race_frames_total", int(g_race_frames_total));
    } else if (g_race_session_frames > 0) {
        if (++g_race_inactive_frames > 600) {
            if (g_race_session_frames > 5400) trophy_unlock(1);
            save_int_config("race_frames_total", int(g_race_frames_total));
            g_race_session_frames = 0;
            g_race_inactive_frames = 0;
        }
    }
}
void trophy_overlay(gbarecomp::HostOverlay* ov) {
    if (!ov || g_trophy_toast.empty() || g_frame > g_trophy_toast_until_frame ||
        !ov->text_supported()) return;
    const float mm = ov->drawable_px_per_mm();
    const float size = 3.2f * mm, pad = 1.2f * mm;
    const float w = ov->text_width(g_trophy_toast.c_str(), size,
                                   gbarecomp::OverlaySpace::Drawable) + pad * 2;
    const float h = size + pad * 2;
    const float x = (ov->drawable_width() - w) / 2.0f;
    const float y = pad * 3.0f;
    ov->fill_rect(x, y, w, h, pad, {0, 0, 0, 190},
                  gbarecomp::OverlaySpace::Drawable);
    ov->text(x + pad, y + pad, size, {255, 220, 120, 255},
             g_trophy_toast.c_str(), gbarecomp::OverlayAlign::Left,
             gbarecomp::OverlaySpace::Drawable);
}

// --- RunOptions seams -------------------------------------------------------

void apply_z_hooks(); // fix11, defined below
bool z_layer_enabled(); // fix11, defined below
void wide_extended_view_frame(const gbarecomp::ExtendedViewFrameInfo* frame) {
    if (frame) g_frame = frame->frame_count;
    update_race_signature();
    trophies_frame();
    apply_wide_hooks(); // survive the runtime's per-run hook reset
    apply_z_hooks();    // mod_runtime disables function hooks on mod reset
    // VRALLY_WIDE_DEBUG=1: scene-gate diagnostics (menu vs race IO/OAM).
    static const int wide_debug = [] {
        const char* env = std::getenv("VRALLY_WIDE_DEBUG");
        return env ? std::atoi(env) : 0;
    }();
    if (wide_debug >= 3 && g_frame % 60 == 0) {
        if (auto* bus = gbarecomp::active_bus()) {
            const std::uint8_t* oam = bus->oam_ptr();
            for (int i = 0; i < 128; ++i) {
                const unsigned a0 = oam[i * 8] | (oam[i * 8 + 1] << 8);
                const unsigned a1 = oam[i * 8 + 2] | (oam[i * 8 + 3] << 8);
                const unsigned a2 = oam[i * 8 + 4] | (oam[i * 8 + 5] << 8);
                int sy = int(a0 & 0xFFu); if (sy >= 160) sy -= 256;
                int sx = int(a1 & 0x1FFu); if (sx >= 256) sx -= 512;
                if (sy <= -64 || sy >= 160 || sx <= -64 || sx >= 240) continue;
                if ((a0 >> 8 & 3u) == 2u) continue; // hidden
                std::fprintf(stderr,
                    "[vrally3] oam f=%llu idx=%d x=%d y=%d shape=%u size=%u "
                    "mode=%u prio=%u tile=%u pal=%u a0=%04x a1=%04x a2=%04x\n",
                    static_cast<unsigned long long>(g_frame), i, sx, sy,
                    a0 >> 14, a1 >> 14, a0 >> 10 & 3u, a2 >> 10 & 3u,
                    a2 & 0x3FFu, a2 >> 12, a0, a1, a2);
            }
        }
    }
    if (wide_debug && (wide_debug >= 2 || g_frame % 120 == 0)) {
        if (auto* bus = gbarecomp::active_bus()) {
            const std::uint8_t* oam = bus->oam_ptr();
            const std::uint8_t* iw = bus->iwram_ptr();
            auto rd16 = [](const std::uint8_t* p) {
                return unsigned(p[0] | (p[1] << 8));
            };
            std::fprintf(stderr,
                "[vrally3] wide-debug frame=%llu active=%d v3d_age=%llu "
                "dispcnt=%04x bg2cnt=%04x bldcnt=%04x fb=%08x "
                "obj0=%04x/%04x/%04x obj1=%04x/%04x/%04x "
                "obj18=%04x/%04x/%04x obj36=%04x/%04x/%04x race=%d\n",
                static_cast<unsigned long long>(g_frame),
                wide_scene_active() ? 1 : 0,
                static_cast<unsigned long long>(
                    g_v3d_seen ? g_frame - g_last_v3d_frame : 9999),
                bus->read16(0x04000000u), bus->read16(0x0400000Cu),
                bus->read16(0x04000050u),
                unsigned(iw[0x3A84] | (iw[0x3A85] << 8) |
                         (iw[0x3A86] << 16) |
                         (std::uint32_t(iw[0x3A87]) << 24)),
                rd16(oam), rd16(oam + 2), rd16(oam + 4),
                rd16(oam + 8), rd16(oam + 10), rd16(oam + 12),
                rd16(oam + 18 * 8), rd16(oam + 18 * 8 + 2),
                rd16(oam + 18 * 8 + 4),
                rd16(oam + 36 * 8), rd16(oam + 36 * 8 + 2),
                rd16(oam + 36 * 8 + 4), race_scene_active() ? 1 : 0);
        }
    }
}


void wide_presentation_request(
    gbarecomp::RunOptions::PresentationRequest* request) {
    if (!request) return;
    const bool active = wide_presentation_active();
    request->crop_top_rows = active ? kCropTopRows : 0;
    // Fixed presentation: one present per guest frame at the GBA's
    // 59.7275 Hz, exactly as the original. No dynamic frame rate,
    // interpolation or configurable VSync (removed after the v1.0.4
    // dynamic-fps experiments flickered and throttled presentation).
    if (active != g_crop_active) {
        g_crop_active = active;
        std::fprintf(stderr,
                     "[vrally3] widescreen 16:9 crop %s (frame %llu)\n",
                     active ? "on" : "off",
                     static_cast<unsigned long long>(g_frame));
    }
}

void invalidate_z_pages(); // fix11, defined below

int wide_ui_get(const char* key, int* value_out) {
    if (!key || std::strcmp(key, kWideUiKey) != 0) return 0;
    *value_out = g_wide_enabled ? 1 : 0;
    return 1;
}

int wide_ui_set(const char* key, int value) {
    if (!key || std::strcmp(key, kWideUiKey) != 0) return 0;
    save_wide_config(value != 0);
    if (!g_wide_env_forced) {
        g_wide_enabled = value != 0;
        // The HD layer skips the cropped top band while widescreen is
        // on; drop it on toggle so 3:2 never shows a stale layer with
        // a missing top. The next raster (within a few frames) refills.
        invalidate_z_pages();
        // Only forget V3D activity when the z-buffer layer is off too:
        // in 3:2 with zres on, race_scene_active() still needs it.
        if (!g_wide_enabled && !z_layer_enabled()) g_v3d_seen = false;
        apply_wide_hooks();
    }
    std::fprintf(stderr, "[vrally3] widescreen 16:9 %s%s\n",
                 g_wide_enabled ? "on" : "off",
                 g_wide_env_forced ? " (VRALLY_WIDE forces this session)"
                                   : "");
    return 1;
}

#ifdef VRALLY_HAVE_RUNTIME_UI
const char* const kZChoices[] = {"Off", "1x", "2x", "3x", "4x",
                                 "5x", "6x", "7x", "8x"};
const int kZChoiceValues[] = {0, 1, 2, 3, 4, 5, 6, 7, 8};
const char* const kTexSmoothChoices[] = {"Off", "Bilinear", "Soft"};
const int kTexSmoothChoiceValues[] = {0, 1, 2};
const RecompRuntimeUiItem kWideUiItems[] = {
    {
        kWideUiKey,
        "Display",
        "Widescreen 16:9 (experimental)",
        "Race only: widens the 3D field of view to fill a 16:9 screen "
        "(sky is cropped, HUD moves into view). Menus keep the native "
        "3:2 view. Screens wider than 16:9 get honest side bars.",
        RECOMP_RUNTIME_UI_BOOL,
        0, 1, 1,
        nullptr, 0, nullptr,
    },
    {
        kArrowsUiKey,
        "Display",
        "Direction arrows",
        "Shows the direction guide arrow during the race. Turn it off "
        "for a clean view; only the arrow is hidden, the rest of the "
        "HUD stays. In widescreen the arrow sits near the top, clear "
        "of the road, in first and third person.",
        RECOMP_RUNTIME_UI_BOOL,
        0, 1, 1,
        nullptr, 0, nullptr,
    },
    {
        "display.zbuffer_resolution",
        "Display",
        "3D z-buffer resolution (experimental)",
        "Race only: re-renders the 3D track/objects host-side with a "
        "z-buffer at this resolution (real detail, no corner artifacts). "
        "HUD, sky, car, trees and particles stay as authored (240x160), "
        "so only the 3D layer gains detail. 2x-4x recommended with "
        "Sharp filtering; higher scales may cost FPS. Menus unchanged.",
        RECOMP_RUNTIME_UI_CHOICE,
        0, 8, 1,
        kZChoices, 9, kZChoiceValues,
    },
    {
        kTexSmoothUiKey,
        "Display",
        "Texture smoothing",
        "Smooths the 3D scene textures like emulator texture filters. "
        "Off is the exact authored image. Bilinear blends neighbouring "
        "texels in the z-buffer layer; Soft blends wider for a softer "
        "look. HUD, menus and text are never smoothed. Needs the 3D "
        "z-buffer resolution above Off to take effect.",
        RECOMP_RUNTIME_UI_CHOICE,
        0, 2, 1,
        kTexSmoothChoices, 3, kTexSmoothChoiceValues,
    },
    {
        "display.screenshot",
        "Display",
        "Take screenshot (PNG)",
        "Saves a PNG of the current frame into the screenshots folder "
        "next to your config/data. On PC, PrintScreen or F12 does the "
        "same during play. Turn this on to capture when you close the menu.",
        RECOMP_RUNTIME_UI_BOOL,
        0, 1, 1,
        nullptr, 0, nullptr,
    },
    {
        "display.screenshot_gallery",
        "Display",
        "Screenshots gallery",
        "Lists the screenshots you have taken (newest first, with "
        "thumbnails and dates). Open it to preview one, export it to "
        "your Downloads folder, or delete it. Turn this on to open the "
        "gallery over the game; Close or Esc returns here.",
        RECOMP_RUNTIME_UI_BOOL,
        0, 1, 1,
        nullptr, 0, nullptr,
    },
    {
        "trophies.first_race", "Trophies", "First race",
        "Local trophy, no server: start your first race.",
        RECOMP_RUNTIME_UI_BOOL, 0, 1, 1, nullptr, 0, nullptr,
    },
    {
        "trophies.finish_race", "Trophies", "Finish a race",
        "Local trophy: drive a full race through to the results/menus.",
        RECOMP_RUNTIME_UI_BOOL, 0, 1, 1, nullptr, 0, nullptr,
    },
    {
        "trophies.endurance", "Trophies", "10 minutes driving",
        "Local trophy: 10 minutes total in races.",
        RECOMP_RUNTIME_UI_BOOL, 0, 1, 1, nullptr, 0, nullptr,
    },
    {
        "trophies.screenshot", "Trophies", "Photo finish (screenshot)",
        "Local trophy: take a screenshot.",
        RECOMP_RUNTIME_UI_BOOL, 0, 1, 1, nullptr, 0, nullptr,
    },
};
#endif

// ---------------------------------------------------------------------------
// Fix11: experimental 3D z-buffer resolution (Off/1x-8x, default Off).
//
// The guest V3D engine projects camera-space polygons destructively into a
// painter queue with no z (see host-fix10-z/NOTAS-FIX10-Z.md). Decline-only
// [[mod_function_hook]] callbacks at the pre-projection block entries
// (A track 0x03003118, B objects 0x030060BC) capture each polygon with its
// camera-space z; at raster entry (0x030033FC) the frame is re-rendered
// host-side at Nx with a z-buffer and perspective-correct UVs, without the
// guest's screen clamp that makes the corner artifacts. The guest runs
// byte-identically: callbacks always decline and only read memory.
//
// Presentation seam: the host image replaces the Mode 4 bitmap BG through
// gba::g_host_bitmap_provider (HD composition at Nx, native centre sample
// at 1x). OBJ (HUD, sky) keeps its hardware priority/blend order. Guest
// overlays drawn into the bitmap after the raster (billboards, car, trees,
// particles) are preserved by mask composition: at particles entry
// (0x030062F0, right after the raster, before particles/billboards) the
// scene-only bitmap page is snapshotted, and the PPU substitutes only
// pixels whose live guest index still equals that snapshot.
//
// With widescreen on, the guest focal length is 108 instead of 128; the
// host projection follows it (read-only) so the mask stays aligned, and
// the anamorphic crop applies to the HD image by fraction as before.
// Off installs no provider and disables the hooks: identical to fix10.
// ---------------------------------------------------------------------------

constexpr const char* kZUiKey = "display.zbuffer_resolution";
constexpr const char* kZHookId = "vrally3-zres";

int g_z_scale = 0;        // 0 off, else 1..8
bool g_z_env_forced = false;
bool g_z_debug = false;
std::uint64_t g_z_last_raster_frame = 0;
bool g_z_raster_seen = false;
int g_z_current_page = -1; // bitmap page the guest is drawing into

struct ZVert {
    std::int32_t z, y, x, v, u; // camera space; u/v are .4 fixed point
};
struct ZPoly {
    std::uint8_t type = 0, bucket = 0, kind = 0, n = 0;
    bool cockpit = false;
    std::uint32_t extra = 0;
    ZVert verts[11];
};
std::vector<ZPoly> g_z_polys;
std::uint64_t g_z_bad = 0, g_z_renders = 0;
double g_z_render_ms_total = 0.0;

struct ZPage {
    std::vector<std::uint16_t> colors; // (240*scale) x (160*scale) RGB555
    std::vector<std::uint8_t> mask;    // same extent
    std::vector<std::uint8_t> scene;   // 240x160 scene-only guest indices
    int scale = 0;
    bool scene_valid = false;
};
ZPage g_z_pages[2];

void invalidate_z_pages() {
    for (auto& page : g_z_pages) page.scene_valid = false;
}

std::uint32_t z_rd32(const std::uint8_t* p) {
    return std::uint32_t(p[0]) | (std::uint32_t(p[1]) << 8) |
           (std::uint32_t(p[2]) << 16) | (std::uint32_t(p[3]) << 24);
}

int z_capture_poly(std::uint32_t kind, std::uint32_t state_addr,
                   const ArmCpuState* cpu) {
    auto* bus = gbarecomp::active_bus();
    if (!bus || !cpu) return 0;
    const std::uint8_t* iw = bus->iwram_ptr();
    const std::uint32_t sp = cpu->R[13];
    if (sp < 0x03000000u || sp + 12 > 0x03008000u) { ++g_z_bad; return 0; }
    const std::uint8_t* stack = iw + (sp & 0x7FFFu);
    const std::uint32_t descriptor = z_rd32(stack);
    const std::uint32_t extra = z_rd32(stack + 4);
    const std::uint32_t n = z_rd32(stack + 8);
    if (n < 3 || n > 11) { ++g_z_bad; return 0; }
    const std::int32_t state =
        static_cast<std::int32_t>(z_rd32(iw + (state_addr & 0x7FFFu)));
    const std::uint32_t buf = sp + (state < 0 ? 232u : 12u);
    if (buf + n * 20 > 0x03008000u) { ++g_z_bad; return 0; }
    ZPoly poly;
    poly.type = static_cast<std::uint8_t>(descriptor & 7u);
    poly.kind = static_cast<std::uint8_t>(kind);
    poly.n = static_cast<std::uint8_t>(n);
    poly.extra = extra;
    if (kind == 0) {
        poly.bucket = iw[0x2D7E];
        poly.cockpit = bus->ewram_ptr()[0x3927C] != 0;
    } else {
        const std::uint32_t flags =
            iw[0x5D20] | (std::uint32_t(iw[0x5D21]) << 8);
        poly.bucket = (flags & 4u) ? 0
                      : (flags & 2u) ? iw[0x5D24] : iw[0x2D7E];
    }
    const std::uint8_t* src = iw + (buf & 0x7FFFu);
    for (std::uint32_t i = 0; i < n; ++i) {
        const std::uint8_t* v = src + i * 20;
        poly.verts[i] = {static_cast<std::int32_t>(z_rd32(v)),
                         static_cast<std::int32_t>(z_rd32(v + 4)),
                         static_cast<std::int32_t>(z_rd32(v + 8)),
                         static_cast<std::int32_t>(z_rd32(v + 12)),
                         static_cast<std::int32_t>(z_rd32(v + 16))};
        if (poly.verts[i].z <= 0) { ++g_z_bad; return 0; }
    }
    // A long gap since the last raster means the previous accumulation
    // never rendered (race exit mid-frame); do not mix it into this frame.
    if (!g_z_polys.empty() && g_z_raster_seen &&
        g_frame - g_z_last_raster_frame > 30)
        g_z_polys.clear();
    if (g_z_polys.size() < 512) g_z_polys.push_back(poly);
    return 0; // decline: guest body runs intact
}

struct ZScreenVert {
    float x, y, inv_z, u_over_z, v_over_z;
};

void z_render_frame() {
    auto* bus = gbarecomp::active_bus();
    if (!bus || g_z_scale <= 0) return;
    const auto t0 = std::chrono::steady_clock::now();
    const std::uint8_t* iw = bus->iwram_ptr();
    const std::uint8_t* ew = bus->ewram_ptr();
    const std::uint8_t* pal = bus->pal_ptr();
    // Bitmap page being drawn: fb pointer var (clear+flip before raster).
    const std::uint32_t fb = z_rd32(iw + 0x3A84);
    int page = -1;
    if (fb == 0x06000000u) page = 0;
    else if (fb == 0x0600A000u) page = 1;
    g_z_current_page = page;
    g_z_last_raster_frame = g_frame;
    g_z_raster_seen = true;
    if (page < 0) { g_z_polys.clear(); return; }
    ZPage& out = g_z_pages[page];
    const int s = g_z_scale;
    const int W = 240 * s, H = 160 * s;
    // Widescreen presents only guest rows 25..159 (the crop), so the
    // HD layer above that band is never shown: do not rasterize or
    // clear it. Toggling widescreen off invalidates the pages (see
    // wide_ui_set) so a stale cropped layer never reaches 3:2.
    const int y0 = g_wide_enabled ? kCropTopRows * s : 0;
    out.colors.resize(std::size_t(W) * H);
    out.mask.assign(std::size_t(W) * H, 0);
    out.scale = s;
    out.scene_valid = false;
    // Inverse-z buffer, reused across renders: nearer = larger, so the
    // depth test needs no division and occluded pixels skip UV math.
    static std::vector<float> zbuf;
    zbuf.assign(std::size_t(W) * H, 0.0f);
    // Palette as RGB555 words once per render, not two byte loads and
    // a shift per covered pixel.
    std::uint16_t pal555[256];
    for (int i = 0; i < 256; ++i)
        pal555[i] = std::uint16_t(pal[i * 2] |
                                  (std::uint16_t(pal[i * 2 + 1]) << 8));
    const float focal = g_wide_enabled ? 108.0f : 128.0f;
    const std::uint8_t tex_flags = iw[0x2D80];
    if (g_z_debug && (tex_flags & 6u))
        std::fprintf(stderr, "[vrally3] zres tex_flags=%u (LOD remap)\n",
                     tex_flags);
    // Near->far (bucket 0 = near), reverse FIFO inside a bucket: the
    // first writer at a pixel is the guest painter's last, so a strict
    // inverse-z test reproduces painter ties and occluded fragments
    // exit before the perspective divide.
    static std::vector<const ZPoly*> order;
    order.clear();
    order.reserve(g_z_polys.size());
    for (const auto& p : g_z_polys) order.push_back(&p);
    std::stable_sort(order.begin(), order.end(),
                     [](const ZPoly* a, const ZPoly* b) {
                         return a->bucket < b->bucket;
                     });
    // Reverse within equal buckets only.
    for (std::size_t i = 0; i < order.size();) {
        std::size_t j = i + 1;
        while (j < order.size() && order[j]->bucket == order[i]->bucket) ++j;
        std::reverse(order.begin() + i, order.begin() + j);
        i = j;
    }
    std::uint64_t covered = 0;
    for (const ZPoly* poly : order) {
        if (poly->type == 2) continue; // guest raster skips type 2
        if (poly->type != 1 && poly->type != 3) continue;
        std::int64_t tex_off = -1;
        if (poly->type == 3) {
            std::uint32_t base = poly->extra;
            if (tex_flags & 6u) {
                // LOD remap in guest raster (flags captured = 0 in race;
                // table/bit mapping from host-fix10-z notes, unverified).
                const std::uint32_t table =
                    (tex_flags & 2u) ? 0x35B8u : 0x35DCu;
                base = 0x02036D38u +
                       (std::uint32_t(iw[table + (poly->bucket >> 3)]) << 8);
            }
            tex_off = std::int64_t(base) - 0x02000000;
            if (tex_off < 0 || tex_off + 0x10000 > 0x40000) continue;
        }
        const std::uint8_t flat_index =
            static_cast<std::uint8_t>(poly->verts[0].u & 0xFF);
        ZScreenVert pts[11];
        for (int i = 0; i < poly->n; ++i) {
            const ZVert& v = poly->verts[i];
            const float inv_z = 1.0f / float(v.z);
            pts[i].x = (120.0f - focal * float(v.x) * inv_z) * float(s);
            pts[i].y = (80.0f - focal * float(v.y) * inv_z) * float(s);
            pts[i].inv_z = inv_z;
            pts[i].u_over_z = (float(v.u) / 16.0f) * inv_z;
            pts[i].v_over_z = (float(v.v) / 16.0f) * inv_z;
        }
        const int y_limit = (poly->kind == 0 && poly->cockpit) ? 104 * s : H;
        for (int t = 1; t + 1 < poly->n; ++t) {
            const ZScreenVert tri[3] = {pts[0], pts[t], pts[t + 1]};
            float min_y = std::min({tri[0].y, tri[1].y, tri[2].y});
            float max_y = std::max({tri[0].y, tri[1].y, tri[2].y});
            if (max_y <= float(y0) || min_y >= float(y_limit)) continue;
            int py0 = std::max(y0, int(std::floor(min_y)));
            int py1 = std::min(y_limit - 1, int(std::floor(max_y)));
            for (int py = py0; py <= py1; ++py) {
                const float cy = float(py) + 0.5f;
                float xs[2], inv_zs[2], uzs[2], vzs[2];
                int hits = 0;
                for (int e = 0; e < 3; ++e) {
                    const ZScreenVert& a = tri[e];
                    const ZScreenVert& b = tri[(e + 1) % 3];
                    if (!((a.y <= cy && cy < b.y) ||
                          (b.y <= cy && cy < a.y)))
                        continue;
                    const float f = (cy - a.y) / (b.y - a.y);
                    xs[hits] = a.x + (b.x - a.x) * f;
                    inv_zs[hits] = a.inv_z + (b.inv_z - a.inv_z) * f;
                    uzs[hits] = a.u_over_z + (b.u_over_z - a.u_over_z) * f;
                    vzs[hits] = a.v_over_z + (b.v_over_z - a.v_over_z) * f;
                    ++hits;
                    if (hits == 2) break;
                }
                if (hits != 2) continue;
                int lo = 0, hi = 1;
                if (xs[1] < xs[0]) { lo = 1; hi = 0; }
                const float span = xs[hi] - xs[lo];
                if (span <= 0.0f) continue;
                int px0 = std::max(0, int(std::ceil(xs[lo] - 0.5f)));
                int px1 = std::min(W - 1, int(std::ceil(xs[hi] - 0.5f)) - 1);
                if (px1 < px0) continue;
                const float step = 1.0f / span;
                float f = (float(px0) + 0.5f - xs[lo]) * step;
                const float d_inv = (inv_zs[hi] - inv_zs[lo]) * step;
                const float d_uz = (uzs[hi] - uzs[lo]) * step;
                const float d_vz = (vzs[hi] - vzs[lo]) * step;
                float inv_z = inv_zs[lo] + (inv_zs[hi] - inv_zs[lo]) * f;
                float uz = uzs[lo] + (uzs[hi] - uzs[lo]) * f;
                float vz = vzs[lo] + (vzs[hi] - vzs[lo]) * f;
                std::size_t at = std::size_t(py) * W + px0;
                for (int px = px0; px <= px1; ++px, ++at) {
                    if (inv_z > zbuf[at]) {
                        {
                            zbuf[at] = inv_z;
                            std::uint8_t index = flat_index;
                            std::uint16_t color = 0;
                            bool have_color = false;
                            if (poly->type == 3) {
                                const float z = 1.0f / inv_z;
                                const float fu = uz * z, fv = vz * z;
                                const int u = int(std::floor(fu)) & 0xFF;
                                const int v = int(std::floor(fv)) & 0xFF;
                                index = ew[tex_off + (v << 8) + u];
                                if (index != 0 && g_tex_smooth > 0) {
                                    // Texture smoothing (emulator-style):
                                    // bilinear over the 256x256 indexed
                                    // texture in palette RGB; Soft averages
                                    // bilinear taps half a texel apart for
                                    // a wider kernel. Index-0 neighbours
                                    // (texture holes) fall back to the
                                    // centre texel so edges do not darken.
                                    auto bilinear = [&](float su, float sv,
                                                        float& r, float& g,
                                                        float& b) {
                                        const float x = su - 0.5f;
                                        const float y = sv - 0.5f;
                                        const int x0 = int(std::floor(x));
                                        const int y0 = int(std::floor(y));
                                        const float fx = x - float(x0);
                                        const float fy = y - float(y0);
                                        r = g = b = 0.0f;
                                        for (int j = 0; j < 2; ++j)
                                            for (int i = 0; i < 2; ++i) {
                                                const int tu = (x0 + i) & 0xFF;
                                                const int tv = (y0 + j) & 0xFF;
                                                std::uint8_t ti =
                                                    ew[tex_off + (tv << 8) + tu];
                                                if (ti == 0) ti = index;
                                                const std::uint16_t c =
                                                    pal555[ti];
                                                const float wgt =
                                                    (i ? fx : 1.0f - fx) *
                                                    (j ? fy : 1.0f - fy);
                                                r += wgt * float(c & 31);
                                                g += wgt * float((c >> 5) & 31);
                                                b += wgt * float((c >> 10) & 31);
                                            }
                                    };
                                    float r, g, b;
                                    if (g_tex_smooth == 1) {
                                        bilinear(fu, fv, r, g, b);
                                    } else {
                                        float r2, g2, b2;
                                        bilinear(fu - 0.5f, fv - 0.5f, r, g, b);
                                        bilinear(fu + 0.5f, fv - 0.5f, r2, g2, b2);
                                        r += r2; g += g2; b += b2;
                                        bilinear(fu - 0.5f, fv + 0.5f, r2, g2, b2);
                                        r += r2; g += g2; b += b2;
                                        bilinear(fu + 0.5f, fv + 0.5f, r2, g2, b2);
                                        r = (r + r2) * 0.25f;
                                        g = (g + g2) * 0.25f;
                                        b = (b + b2) * 0.25f;
                                    }
                                    auto q5 = [](float v) {
                                        return std::uint16_t(std::clamp(
                                            int(std::lround(v)), 0, 31));
                                    };
                                    color = std::uint16_t(q5(r) |
                                            (q5(g) << 5) | (q5(b) << 10));
                                    have_color = true;
                                }
                            }
                            if (index != 0) {
                                if (!out.mask[at]) ++covered;
                                out.mask[at] = 1;
                                out.colors[at] = have_color ? color
                                                            : pal555[index];
                            } else {
                                // Texture hole: depth still occludes
                                // farther polygons, sky OBJ shows through.
                                if (out.mask[at]) --covered;
                                out.mask[at] = 0;
                            }
                        }
                    }
                    inv_z += d_inv; uz += d_uz; vz += d_vz;
                }
            }
        }
    }
    const double ms = std::chrono::duration<double, std::milli>(
                          std::chrono::steady_clock::now() - t0)
                          .count();
    g_z_render_ms_total += ms;
    ++g_z_renders;
    if (g_z_debug && (g_z_renders % 20 == 1))
        std::fprintf(stderr,
                     "[vrally3] zres render #%llu page=%d polys=%zu "
                     "covered=%llu/%d render=%.2fms avg=%.2fms bad=%llu\n",
                     static_cast<unsigned long long>(g_z_renders), page,
                     g_z_polys.size(),
                     static_cast<unsigned long long>(covered), W * H, ms,
                     g_z_render_ms_total / double(g_z_renders),
                     static_cast<unsigned long long>(g_z_bad));
    g_z_polys.clear();
}

int z_hook(std::uint32_t addr, int /*thumb*/, ArmCpuState* cpu) {
    if (g_z_scale <= 0) return 0;
    // V3D activity must be stamped here too, not only by the widescreen
    // overrides: race_scene_active() requires recent V3D activity, and
    // with widescreen OFF (3:2) those callbacks are never installed, so
    // the HD provider was gated off and the z-buffer resolution never
    // composed outside 16:9. The IO/OAM race signature still gates
    // menus/pause, so stamping activity in menu V3D scenes is harmless.
    note_v3d_activity();
    switch (addr) {
        case 0x03003118u: return z_capture_poly(0, 0x03002D60u, cpu);
        case 0x030060BCu: return z_capture_poly(1, 0x03005D10u, cpu);
        case 0x030033FCu: z_render_frame(); return 0;
        case 0x030062F0u: {
            // Scene-only snapshot: raster done, particles/billboards not yet.
            auto* bus = gbarecomp::active_bus();
            if (bus && g_z_current_page >= 0) {
                ZPage& page = g_z_pages[g_z_current_page];
                const std::uint8_t* vram = bus->vram_ptr();
                page.scene.resize(240 * 160);
                std::memcpy(page.scene.data(),
                            vram + g_z_current_page * 0xA000, 240 * 160);
                // Valid even if the player just changed scale: the
                // layer still maps correctly (host scale vs frame
                // scale is a ratio in the compositor), and rejecting
                // it would flash one native-resolution frame.
                page.scene_valid = page.scale > 0 && !page.colors.empty();
                if (g_z_debug && g_z_renders % 600 == 1) {
                    std::uint64_t nz = 0;
                    for (std::uint8_t b : page.scene) nz += b != 0;
                    std::fprintf(stderr,
                                 "[vrally3] zres scene snapshot page=%d "
                                 "nz=%llu disp=%04x\n",
                                 g_z_current_page,
                                 static_cast<unsigned long long>(nz),
                                 bus->read16(0x04000000u));
                }
            }
            return 0;
        }
        default: return 0;
    }
}

struct ZHookRegistrar {
    ZHookRegistrar() {
        for (std::uint32_t addr :
             {0x03003118u, 0x030060BCu, 0x030033FCu, 0x030062F0u})
            gba_mod_register_function_entry_plugin(kZHookId, addr, 0, &z_hook);
    }
};
ZHookRegistrar g_z_hook_registrar;

int z_host_bitmap_provider(int page, gba::HostBitmapLayer* out) {
    if (g_z_scale <= 0 || page < 0 || page > 1 || !out) return 0;
    // Race only, by IO/OAM signature: menus also run the V3D engine
    // (stage map, mode sign) and the host layer must never replace
    // menu bitmap pixels.
    if (!race_scene_active()) return 0;
    // Race only: V3D raster every ~3 PPU frames; menus/pause/results stop
    // it and fall back to the guest bitmap within a few frames.
    if (!g_z_raster_seen || g_frame - g_z_last_raster_frame > 9) return 0;
    const ZPage& p = g_z_pages[page];
    if (!p.scene_valid || p.scale <= 0 || p.colors.empty()) return 0;
    out->colors = p.colors.data();
    out->mask = p.mask.data();
    out->scene_index = p.scene.data();
    out->scale = p.scale;
    return 1;
}

bool z_layer_enabled() { return g_z_scale > 0; }

void apply_z_hooks() {
    gba_mod_set_function_hook_enabled(kZHookId, g_z_scale > 0 ? 1 : 0);
    gba::g_host_bitmap_provider =
        g_z_scale > 0 ? &z_host_bitmap_provider : nullptr;
}

int z_presentation_scale_floor() { return g_z_scale >= 2 ? g_z_scale : 1; }

bool z_scale_valid(int value) { return value >= 0 && value <= 8; }

// --- config.ini persistence: [VRally3] zres_scale = 0..8 ------------------
int load_z_config() {
    if (g_config_path.empty()) return 0;
    std::ifstream input(g_config_path);
    std::string line;
    bool in_section = false;
    while (std::getline(input, line)) {
        const auto start = line.find_first_not_of(" \t");
        if (start == std::string::npos) continue;
        if (line[start] == '[') {
            in_section = line.compare(start, 9, "[VRally3]") == 0;
            continue;
        }
        if (!in_section) continue;
        const auto eq = line.find('=', start);
        if (eq == std::string::npos) continue;
        const auto key_end = line.find_last_not_of(" \t", eq - 1);
        if (line.substr(start, key_end - start + 1) != "zres_scale") continue;
        const int value = std::atoi(line.c_str() + eq + 1);
        return z_scale_valid(value) ? value : 0;
    }
    return 0;
}

void save_z_config(int scale) {
    if (g_config_path.empty()) return;
    std::vector<std::string> lines;
    {
        std::ifstream input(g_config_path);
        std::string line;
        bool in_section = false;
        while (std::getline(input, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            const auto start = line.find_first_not_of(" \t");
            if (start != std::string::npos && line[start] == '[')
                in_section = line.compare(start, 9, "[VRally3]") == 0;
            if (in_section && start != std::string::npos &&
                line[start] != '[') {
                const auto eq = line.find('=', start);
                if (eq != std::string::npos) {
                    const auto key_end = line.find_last_not_of(" \t", eq - 1);
                    if (line.substr(start, key_end - start + 1) == "zres_scale")
                        continue;
                }
            }
            lines.push_back(line);
        }
    }
    std::ofstream output(g_config_path, std::ios::trunc);
    if (!output) return;
    bool inserted = false;
    for (const auto& kept : lines) {
        output << kept << '\n';
        const auto start = kept.find_first_not_of(" \t");
        if (!inserted && start != std::string::npos &&
            kept.compare(start, 9, "[VRally3]") == 0) {
            output << "zres_scale = " << scale << '\n';
            inserted = true;
        }
    }
    if (!inserted)
        output << "\n[VRally3]\nzres_scale = " << scale << '\n';
}

int z_ui_get(const char* key, int* value_out) {
    if (!key || std::strcmp(key, kZUiKey) != 0) return 0;
    *value_out = g_z_scale;
    return 1;
}

int z_ui_set(const char* key, int value) {
    if (!key || std::strcmp(key, kZUiKey) != 0) return 0;
    if (!z_scale_valid(value)) value = 0;
    save_z_config(value);
    if (!g_z_env_forced) {
        g_z_scale = value;
        g_z_polys.clear();
        apply_z_hooks();
    }
    std::fprintf(stderr, "[vrally3] z-buffer resolution %dx%s\n", g_z_scale,
                 g_z_env_forced ? " (VRALLY_ZRES forces this session)" : "");
    return 1;
}

int arrows_ui_get(const char* key, int* value_out) {
    if (!key || std::strcmp(key, kArrowsUiKey) != 0) return 0;
    *value_out = g_arrows_enabled ? 1 : 0;
    return 1;
}

int arrows_ui_set(const char* key, int value) {
    if (!key || std::strcmp(key, kArrowsUiKey) != 0) return 0;
    save_arrows_config(value != 0);
    if (!g_arrows_env_forced) {
        g_arrows_enabled = value != 0;
        apply_wide_hooks();
    }
    std::fprintf(stderr, "[vrally3] direction arrows %s%s\n",
                 g_arrows_enabled ? "on" : "off",
                 g_arrows_env_forced ? " (VRALLY_ARROWS forces this session)"
                                     : "");
    return 1;
}

int tex_smooth_ui_get(const char* key, int* value_out) {
    if (!key || std::strcmp(key, kTexSmoothUiKey) != 0) return 0;
    *value_out = g_tex_smooth;
    return 1;
}

int tex_smooth_ui_set(const char* key, int value) {
    if (!key || std::strcmp(key, kTexSmoothUiKey) != 0) return 0;
    if (value < 0 || value > 2) value = 0;
    save_int_config("texture_smoothing", value);
    if (!g_tex_smooth_env_forced) g_tex_smooth = value;
    std::fprintf(stderr, "[vrally3] texture smoothing %s%s\n",
                 g_tex_smooth == 2 ? "soft"
                 : g_tex_smooth == 1 ? "bilinear" : "off",
                 g_tex_smooth_env_forced
                     ? " (VRALLY_TEXSMOOTH forces this session)" : "");
    return 1;
}

int trophy_ui_get(const char* key, int* value_out) {
    if (!key) return 0;
    if (std::strcmp(key, "display.screenshot") == 0) { *value_out = 0; return 1; }
    if (std::strcmp(key, "display.screenshot_gallery") == 0) {
        *value_out = 0;
        return 1;
    }
    static const char* const kKeys[4] = {
        "trophies.first_race", "trophies.finish_race",
        "trophies.endurance", "trophies.screenshot"};
    for (int i = 0; i < 4; ++i)
        if (std::strcmp(key, kKeys[i]) == 0) {
            trophies_load();
            *value_out = g_trophy[i] ? 1 : 0;
            return 1;
        }
    return 0;
}
int trophy_ui_set(const char* key, int value) {
    if (!key) return 0;
    if (std::strcmp(key, "display.screenshot") == 0) {
        if (value) {
            gbarecomp::capture::request_screenshot();
            trophy_unlock(3);
        }
        return 1;
    }
    if (std::strcmp(key, "display.screenshot_gallery") == 0) {
        if (value) gbarecomp::capture::request_gallery();
        return 1;
    }
    // Trophy rows are display-only; toggling them changes nothing.
    return trophy_ui_get(key, &value);
}
int ui_get_all(const char* key, int* value_out) {
    return wide_ui_get(key, value_out) || arrows_ui_get(key, value_out) ||
           z_ui_get(key, value_out) || tex_smooth_ui_get(key, value_out) ||
           trophy_ui_get(key, value_out);
}
int ui_set_all(const char* key, int value) {
    return wide_ui_set(key, value) || arrows_ui_set(key, value) ||
           z_ui_set(key, value) || tex_smooth_ui_set(key, value) ||
           trophy_ui_set(key, value);
}

void configure_game(gbarecomp::RunOptions& opts, bool mobile) {
    opts.launcher_native_save_bytes = 512;
    opts.builtin_game_name = "V-Rally 3";
    opts.builtin_rom_sha1 = "edc0dce8388b92e89bbe34cdeefc1320f4c392a1";
    opts.builtin_rom_crc32 = 0x02D20287u;
    opts.mod_game_id = "v-rally-3-eu";
    opts.launcher_region = "Europe";
    opts.launcher_game_config = GBARECOMP_DEFAULT_GAME_CONFIG;
    // Android declares the BIOS optional (biosRequired=false); the runtime
    // must agree or it refuses to launch without a BIOS image and Play
    // silently does nothing. HLE/native BIOS services cover the boot.
    opts.bios_free_supported = true;
    opts.launcher_expose_widescreen = false;
    // PC/Android menu parity: no Mods section on PC either, and the same
    // Crash log access Android has (Logs: view last error / export).
    opts.launcher_hide_mods = true;
    opts.launcher_expose_crash_log = true;
    opts.freely_resizable_window = true;
    // V-Rally 3's V3D engine software-rasterizes into a 240x160 Mode 4
    // bitmap; there is no affine BG for the framework to resample at a
    // higher internal resolution (that would need intercepting the guest
    // rasterizer). Offer honest presentation supersampling instead,
    // capped at 8x (experimental), default 1x.
    opts.presentation_supersampling_only = true;
    opts.max_resolution_scale = 8;
    // Sharp presentation by default: the GBA launcher profile defaults
    // to linear filtering, which blurs the 240x160 bitmap (and the HD
    // z-buffer layer) at any non-integer window scale -- raising the
    // resolution then looks softer, not sharper. Sharp-bilinear keeps
    // authored pixels crisp at 1x and presents HD scales with nearest
    // sampling. Exposed in the launcher so players can still pick
    // Linear/Nearest; existing config.ini values are respected.
    opts.launcher_expose_sharp_filter = true;
    opts.launcher_default_sharp_filter = true;
    opts.launcher_expose_adaptive_view = false;
    // Fix9 anamorphic widescreen: per-frame hook installs the guest
    // overrides, per-present request crops only while the V3D race scene
    // is active, and the Display menu gets the persistent toggle.
    opts.extended_view_frame = &wide_extended_view_frame;
    opts.host_overlay = &trophy_overlay;
    opts.presentation_request = &wide_presentation_request;
#ifdef VRALLY_HAVE_RUNTIME_UI
    opts.ui_extra_items = kWideUiItems;
    opts.ui_extra_item_count =
        sizeof(kWideUiItems) / sizeof(kWideUiItems[0]);
#endif
    opts.ui_get = &ui_get_all;
    opts.ui_set = &ui_set_all;
    // Fix11 z-buffer resolution drives the presentation scale floor so
    // its Nx detail reaches the screen (supersampling can raise further).
    opts.presentation_scale_floor = &z_presentation_scale_floor;
    if (mobile) {
        opts.ui_touch_friendly = true;
        opts.orientation = gbarecomp::RunOptions::Orientation::Landscape;
    }
}

int prepare_game_arguments(std::vector<std::string>& args,
                           gbarecomp::RunOptions& opts, bool) {
    // Resolve config.ini exactly where the launcher/runtime keep it, then
    // seed the toggle before run_game() (extended_view_frame installs the
    // hooks). VRALLY_WIDE=1/0 forces the session (host tests).
    const auto player_dir = gbarecomp::player_config_directory(
        opts, args.empty() ? nullptr : args[0].c_str());
    g_config_path = gbarecomp::player_config_file(
                        player_dir, opts.launcher_config_filename,
                        "config.ini")
                        .string();
    g_wide_enabled = load_wide_config();
    if (const char* env = std::getenv("VRALLY_WIDE")) {
        if (env[0] == '1' || env[0] == '0') {
            g_wide_env_forced = true;
            g_wide_enabled = env[0] == '1';
        }
    }
    g_arrows_enabled = load_arrows_config();
    if (const char* env = std::getenv("VRALLY_ARROWS")) {
        if (env[0] == '1' || env[0] == '0') {
            g_arrows_env_forced = true;
            g_arrows_enabled = env[0] == '1';
        }
    }
    if (!g_arrows_enabled)
        std::fprintf(stderr, "[vrally3] direction arrows off%s\n",
                     g_arrows_env_forced ? " (VRALLY_ARROWS)" : " (config.ini)");
    if (g_wide_enabled)
        std::fprintf(stderr, "[vrally3] widescreen 16:9 on%s\n",
                     g_wide_env_forced ? " (VRALLY_WIDE)" : " (config.ini)");
    g_tex_smooth = load_int_config("texture_smoothing", 0);
    if (g_tex_smooth < 0 || g_tex_smooth > 2) g_tex_smooth = 0;
    if (const char* env = std::getenv("VRALLY_TEXSMOOTH")) {
        const int value = std::atoi(env);
        if (value >= 0 && value <= 2) {
            g_tex_smooth_env_forced = true;
            g_tex_smooth = value;
        }
    }
    std::fprintf(stderr, "[vrally3] texture smoothing %s\n",
                 g_tex_smooth == 2 ? "soft"
                 : g_tex_smooth == 1 ? "bilinear" : "off");
    // Fix11 z-buffer resolution: config.ini, VRALLY_ZRES=0..8 forces
    // the session (host tests), VRALLY_Z_DEBUG=1 logs capture/render stats.
    g_z_scale = load_z_config();
    if (const char* env = std::getenv("VRALLY_ZRES")) {
        const int value = std::atoi(env);
        if (z_scale_valid(value)) {
            g_z_env_forced = true;
            g_z_scale = value;
        }
    }
    if (const char* env = std::getenv("VRALLY_Z_DEBUG"))
        g_z_debug = env[0] == '1';
    // Diagnostic line: the desktop native-gpu backend ignores the host
    // z-buffer layer entirely (native draw jobs bypass
    // g_host_bitmap_provider in gba_ppu.cpp) while the CPU rasterizer
    // still runs -- pixelated AND slow. Desktop builds therefore use
    // the legacy scanline backend, like Android and v1.0.1. This line
    // lets a log prove which backend/profile a build really has.
    std::fprintf(stderr,
                 "[vrally3] build profile=%s backend=%s zres=%d wide=%d\n",
#ifdef GBARECOMP_BUILD_PROFILE
                 GBARECOMP_BUILD_PROFILE,
#else
                 "?",
#endif
#ifdef GBARECOMP_ANDROID_LEGACY_RENDERER
                 "legacy-scanline (host HD layer composes)",
#elif defined(GBARECOMP_NATIVE_DRAW_JOBS)
                 "native-gpu (host HD layer IGNORED)",
#else
                 "scanline",
#endif
                 g_z_scale, g_wide_enabled ? 1 : 0);
    if (g_z_scale > 0)
        std::fprintf(stderr, "[vrally3] z-buffer resolution %dx%s\n",
                     g_z_scale,
                     g_z_env_forced ? " (VRALLY_ZRES)" : " (config.ini)");
    return -1;
}
}  // namespace

namespace gbarecomp {
GameEntry game_entry() {
    return {configure_game, prepare_game_arguments};
}
}  // namespace gbarecomp
