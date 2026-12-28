#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <map>
#include <string>
#include <cstdio>
#include <cassert>
#include <cmath>
#include "scssdk_telemetry.h"

struct Subscription { scs_telemetry_channel_callback_t callback; scs_context_t context; };
std::map<std::pair<std::string,scs_u32_t>,Subscription> fields;
std::map<scs_event_t,scs_telemetry_event_callback_t> events;
SCSAPI_RESULT onEvent(scs_event_t event, scs_telemetry_event_callback_t fn, scs_context_t) {
    events[event]=fn; return SCS_RESULT_ok;
}
SCSAPI_RESULT onField(scs_string_t name, scs_u32_t index, scs_value_type_t, scs_u32_t flags,
                      scs_telemetry_channel_callback_t fn, scs_context_t ctx) {
    assert(flags & SCS_TELEMETRY_CHANNEL_FLAG_no_value);
    fields[{name,index}]={fn,ctx}; return SCS_RESULT_ok;
}
void emit(const char* name, const scs_value_t* v, scs_u32_t index=SCS_U32_NIL) {
    auto sub=fields.at({name,index});
    sub.callback(name,index,v,sub.context);
}
void fire(scs_event_t id){events.at(id)(id,nullptr,nullptr);}
int main() {
    auto dll=LoadLibraryW(L".\\artifacts\\plugin\\WheelTelemetry.dll");
    assert(dll);
    auto init=reinterpret_cast<decltype(&scs_telemetry_init)>(GetProcAddress(dll,"scs_telemetry_init"));
    auto done=reinterpret_cast<decltype(&scs_telemetry_shutdown)>(GetProcAddress(dll,"scs_telemetry_shutdown"));
    assert(init && done);
    scs_telemetry_init_params_v101_t api{};
    api.register_for_event=onEvent; api.register_for_channel=onField;
    assert(init(0,&api)==SCS_RESULT_unsupported);
    assert(init(SCS_TELEMETRY_VERSION_1_01,&api)==SCS_RESULT_ok);
    auto name=L"Local\\ETS2.iPhone.Wheel.Telemetry.1.test."+std::to_wstring(GetCurrentProcessId());
    HANDLE map=OpenFileMappingW(FILE_MAP_READ,FALSE,name.c_str());
    assert(map);
    auto buf=static_cast<const unsigned char*>(MapViewOfFile(map,FILE_MAP_READ,0,0,64));
    assert(buf && buf[60]==1);
    scs_value_t v{};
    fire(SCS_TELEMETRY_EVENT_started);
    v.value_float.value=25; emit("truck.speed",&v);
    v.value_s32.value=-1; emit("truck.displayed.gear",&v);
    v.value_bool.value=1; emit("truck.light.lblinker",&v);
    v.value_fplacement.orientation.heading=.75f; emit("truck.head.offset",&v);
    fire(SCS_TELEMETRY_EVENT_frame_end);
    assert((buf[0]&1)==0 && buf[60]==0 && buf[28]==1 && buf[16]==0x47);
    assert(*reinterpret_cast<const float*>(buf+20)==25);
    assert(*reinterpret_cast<const float*>(buf+32)==90);
    assert(*reinterpret_cast<const int*>(buf+24)==-1);
    v.value_float.value=.06f; emit("truck.wheel.suspension.deflection",&v,0);
    v.value_float.value=.04f; emit("truck.wheel.suspension.deflection",&v,1);
    v.value_fvector.x=12; v.value_fvector.y=-3; v.value_fvector.z=7;
    emit("truck.local.acceleration.linear",&v);
    v.value_bool.value=1; emit("truck.hazard.warning",&v);
    emit("truck.brake.parking",&v);
    v.value_float.value=19.5f; emit("truck.cruise_control",&v);
    fire(SCS_TELEMETRY_EVENT_frame_end);
    assert((buf[16]&63)==63 && buf[28]==0x55);
    assert(*reinterpret_cast<const float*>(buf+40)==12);
    assert(*reinterpret_cast<const float*>(buf+44)==-3);
    assert(*reinterpret_cast<const float*>(buf+48)==7);
    assert(*reinterpret_cast<const float*>(buf+52)==.06f);
    assert(*reinterpret_cast<const float*>(buf+56)==.04f);
    emit("truck.cruise_control",nullptr);
    emit("truck.hazard.warning",nullptr);
    emit("truck.brake.parking",nullptr);
    emit("truck.light.lblinker",nullptr);
    fire(SCS_TELEMETRY_EVENT_paused);
    assert(buf[60]==1 && buf[28]==0);
    done();
    assert(init(SCS_TELEMETRY_VERSION_1_01,&api)==SCS_RESULT_ok);
    assert(!buf[16]);
    done(); UnmapViewOfFile(buf); CloseHandle(map); FreeLibrary(dll);
    std::puts("PASS SDK initialization, readback, channels, pause and reload");
}
