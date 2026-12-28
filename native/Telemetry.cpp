// ETS2 calls the SDK on its game thread. No I/O or network waits in callbacks.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <cstdint>
#include <cmath>
#include <algorithm>
#include <cstring>
#include <cwchar>
#include "scssdk_telemetry.h"
#include "eurotrucks2/scssdk_telemetry_eut2.h"

namespace {
constexpr auto name = L"Local\\ETS2.iPhone.Wheel.Telemetry.1";
struct Snapshot {
    volatile LONG sequence;
    uint32_t magic;
    uint64_t millis;
    uint32_t valid;
    float speed;
    int32_t gear;
    uint32_t lamps;
    float yaw, pitch, ax, ay, az, left, right;
    uint32_t paused;
};
static_assert(sizeof(Snapshot) == 64);
HANDLE mapping{};
Snapshot *shared{};
Snapshot current{};
bool paused = true;
enum Field : uintptr_t { Speed, Gear, Head, Accel, Left, Right, LeftLight, RightLight,
                        Hazard, High, Park, Low, Cruise };

void closeMap() {
    if (shared) UnmapViewOfFile(shared);
    if (mapping) CloseHandle(mapping);
    shared = nullptr;
    mapping = nullptr;
}

void publish() {
    if (!shared) return;
    current.millis = GetTickCount64();
    current.paused = paused;
    // An odd serial marks a write in progress. The reader retries next tick.
    InterlockedIncrement(&shared->sequence);
    std::memcpy(&shared->magic, &current.magic, sizeof(Snapshot)-sizeof(LONG));
    InterlockedIncrement(&shared->sequence);
}

SCSAPI_VOID gameEvent(const scs_event_t event, const void*, const scs_context_t) {
    if (event == SCS_TELEMETRY_EVENT_paused) paused = true;
    if (event == SCS_TELEMETRY_EVENT_started) paused = false;
    publish();
}

SCSAPI_VOID channel(const scs_string_t, const scs_u32_t, const scs_value_t* const value,
                    const scs_context_t context) {
    const auto field = static_cast<Field>(reinterpret_cast<uintptr_t>(context));
    const uint32_t flag = 1u << field;
    if (!value) {
        current.valid &= ~flag;
        if (field >= LeftLight) current.lamps &= ~(1u << (field-LeftLight));
        return;
    }
    current.valid |= flag;
    switch (field) {
    case Speed: current.speed = value->value_float.value; break;
    case Gear: current.gear = value->value_s32.value; break;
    case Head: {
        auto o = value->value_fplacement.orientation;
        current.yaw = std::remainder(o.heading, 1.0f) * -360.0f;
        current.pitch = o.pitch * -360.0f;
        break;
    }
    case Accel: {
        auto v = value->value_fvector;
        current.ax = v.x; current.ay = v.y; current.az = v.z;
        break;
    }
    case Left: current.left = value->value_float.value; break;
    case Right: current.right = value->value_float.value; break;
    default: {
        bool on = field == Cruise ? value->value_float.value > .01f : value->value_bool.value != 0;
        auto bit = 1u << (field - LeftLight);
        current.lamps = on ? (current.lamps | bit) : (current.lamps & ~bit);
    }
    }
}
} // namespace

SCSAPI_RESULT scs_telemetry_init(const scs_u32_t version,
                                  const scs_telemetry_init_params_t *const params) {
    if (version != SCS_TELEMETRY_VERSION_1_01) return SCS_RESULT_unsupported;
    const auto *api = static_cast<const scs_telemetry_init_params_v101_t*>(params);
    if (!api || shared) return SCS_RESULT_generic_error;
    // SCS always provides a game id. Keep the offline harness out of a running game's map.
    wchar_t testName[96]{};
    if (!api->common.game_id) swprintf_s(testName, L"%ls.test.%lu", name, GetCurrentProcessId());
    mapping = CreateFileMappingW(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE, 0, sizeof(Snapshot),
                                 api->common.game_id ? name : testName);
    if (!mapping) return SCS_RESULT_generic_error;
    shared = static_cast<Snapshot*>(MapViewOfFile(mapping, FILE_MAP_WRITE, 0, 0, sizeof(Snapshot)));
    if (!shared) { closeMap(); return SCS_RESULT_generic_error; }
    InterlockedExchange(&shared->sequence, 0);
    std::memset(&current, 0, sizeof(current));
    current.magic = 0x31574D54;
    paused = true;
    publish();
    for (auto event : {SCS_TELEMETRY_EVENT_frame_end, SCS_TELEMETRY_EVENT_paused, SCS_TELEMETRY_EVENT_started}) {
        if (api->register_for_event(event, gameEvent, nullptr) != SCS_RESULT_ok) {
            closeMap(); return SCS_RESULT_generic_error;
        }
    }
    auto bind = [api](Field field, const char *id, scs_value_type_t type, scs_u32_t index = SCS_U32_NIL) {
        return api->register_for_channel(id, index, type, SCS_TELEMETRY_CHANNEL_FLAG_no_value,
            channel, reinterpret_cast<void*>(static_cast<uintptr_t>(field))) == SCS_RESULT_ok;
    };
    if (!bind(Speed, SCS_TELEMETRY_TRUCK_CHANNEL_speed, SCS_VALUE_TYPE_float) ||
        !bind(Gear, SCS_TELEMETRY_TRUCK_CHANNEL_displayed_gear, SCS_VALUE_TYPE_s32)) {
        closeMap(); return SCS_RESULT_generic_error;
    }
    bind(Head, SCS_TELEMETRY_TRUCK_CHANNEL_head_offset, SCS_VALUE_TYPE_fplacement);
    bind(Accel, SCS_TELEMETRY_TRUCK_CHANNEL_local_linear_acceleration, SCS_VALUE_TYPE_fvector);
    bind(Left, SCS_TELEMETRY_TRUCK_CHANNEL_wheel_susp_deflection, SCS_VALUE_TYPE_float, 0);
    bind(Right, SCS_TELEMETRY_TRUCK_CHANNEL_wheel_susp_deflection, SCS_VALUE_TYPE_float, 1);
    bind(LeftLight, SCS_TELEMETRY_TRUCK_CHANNEL_light_lblinker, SCS_VALUE_TYPE_bool);
    bind(RightLight, SCS_TELEMETRY_TRUCK_CHANNEL_light_rblinker, SCS_VALUE_TYPE_bool);
    bind(Hazard, SCS_TELEMETRY_TRUCK_CHANNEL_hazard_warning, SCS_VALUE_TYPE_bool);
    bind(High, SCS_TELEMETRY_TRUCK_CHANNEL_light_high_beam, SCS_VALUE_TYPE_bool);
    bind(Park, SCS_TELEMETRY_TRUCK_CHANNEL_parking_brake, SCS_VALUE_TYPE_bool);
    bind(Low, SCS_TELEMETRY_TRUCK_CHANNEL_light_low_beam, SCS_VALUE_TYPE_bool);
    bind(Cruise, SCS_TELEMETRY_TRUCK_CHANNEL_cruise_control, SCS_VALUE_TYPE_float);
    if (api->common.log) api->common.log(SCS_LOG_TYPE_message, "[Wheel] Telemetry ready");
    return SCS_RESULT_ok;
}

SCSAPI_VOID scs_telemetry_shutdown(void) {
    paused = true;
    publish();
    closeMap();
}
