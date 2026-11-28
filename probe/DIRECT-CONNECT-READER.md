# Direct endpoint candidate readback

Build 26976905, Win64 Shipping SHA-256
`7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`.
Addresses below are RVAs from the PE image base. Evidence comes from the
matching offline executable and the unhooked UE4SS dump in
`probe/dumps/7ead11e2/unhooked`. The reader is compiled as an internal C++
function. No Lua binding, public tool, or native editor callback is installed.

## Candidate layout and callback

The active `ARoadBuildingActor.m_GeoEdit` pointer is at `+0xd80`.
`URoadGeoEditComponent.m_DirectConnectTips` is a `TArray` at `+0x2e0`
with data at `+0`, count at `+8`, and capacity at `+0xc`. Row stride is
`0x30`. The selected-tip copy at component `+0x2f0` is hover state and
is outside the reader.

| Row offset | Field | Static evidence |
| --- | --- | --- |
| `+0x00` | Source core road ID, int32 | Producer `0x574ad1a`, first core lookup `0x5762cc1` |
| `+0x04` | Source is head, byte | Producer `0x574ad20`, first endpoint flag `0x5762d09` |
| `+0x08` | Target core road ID, int32 | Producer `0x574ad25`, second core lookup `0x5762cd3` |
| `+0x0c` | Target is head, byte | Producer `0x574ad2a`, second endpoint flag `0x5762d02` |
| `+0x10` | Target point, three doubles | Producer `0x574ad2f`–`0x574ad43`, unused by the reader |
| `+0x28` | Widget weak object index and serial, two int32s | Component creation path `0x576cf4c` calls weak assignment `0x1675b90`. Lookup `0x5761be0` resolves the row handle at `0x5761ccd`–`0x5761cd8`. |

The reflected `DirectConnectRoad` thunk is `0x55558b0`. Its body
`0x575e230` uses the selected source road and the requested head flag to
generate candidates. Candidate construction passes head (`1`) at
`0x5757ca5` and tail (`0`) at `0x5757d44` with the corresponding
target geometry. The reflected `OnDirectConnectPointReleased` thunk
`0x555c870` calls `0x578da90`. Native release looks up the supplied
widget at `0x578daa8`, rejects target ID `-1`, then passes the row to
`0x5762cb0` with its commit flag set. Hover goes through `0x555c7f0`
to `0x578da10` and copies a matching row into selected-tip state. The
reader takes a snapshot of the generated array and performs neither callback.

## Widget identity and bounds

The weak resolver at `0x1677840` uses the same `GUObjectArray` recorded
in the dump at RVA `0xb08b240`. It bounds the index against the count
at registry `+8`, splits the index into 65,536-object chunks and uses
`0x18`-byte items. The item holds flags at `+4`, the UObject pointer
at `+8` and the serial at `+0x10`. The native resolver rejects serial
mismatches and flags matching `0x10200000`. Weak assignment
`0x1675ba1` confirms the UObject index at `+0xc`. The object class
read at `0x2adc141` confirms the UObject class pointer at `+0x10`.

`read_direct_connect_candidate` requires the verified build digest and
matching instructions in the loaded PE image. Call on the game thread
with the active editor's reflected `m_GeoEdit` and exact reflected
`RoadGeoEditComponent` and `ScreenPointWidgetComponent` UClass
addresses. The reader verifies that the component is registered, bounds
the array to 256 rows, and requires one exact source/target tuple and
endpoint flag pair with a unique widget handle. It resolves that handle
and checks class, object index, serial, flags, and a final reread of the
array header and winning row. A result contains the widget address,
index and serial as a transient identity. A future adapter must reacquire
this observation on the game thread immediately before any use.

The [historical connector experiment](REPORT.md#原生端点连接的横断面试验)
established the connector result for ordinary roads. The reader has
synthetic offline coverage. Availability of a matching tip for ramp
stubs 2 tail and 3 head still needs game evidence.
