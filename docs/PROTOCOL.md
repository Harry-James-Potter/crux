# The pods' Bluetooth protocol

What Crux uses, as found by [sasodoma/blazepod-hacking](https://github.com/sasodoma/blazepod-hacking) (the unlock) and
[Snerls/blazepod](https://github.com/Snerls/blazepod) (scanning, write types, the advertisement's age). Crux's code for it
is its own: `CruxKit/Sources/CruxKit/PodProtocol.swift`, tested in `PodProtocolTests`.

## Services

| What | Service | Characteristic | How |
| --- | --- | --- | --- |
| Unlock | `6E400001-B5A3-F393-E0A9-E50E24DCCA9E` (UART) | `6E400002-…` (RX) | write with response, once per connection |
| Colour | `50C97BFA-4CB8-4C84-B745-0E58A0280CD6` | `50C912A2-4CB8-4C84-B745-0E58A0280CD6` | write without response |
| Taps | `50C928BD-4CB8-4C84-B745-0E58A0280CD6` | `50C9727E-4CB8-4C84-B745-0E58A0280CD6` | notify |
| Firmware update | Nordic buttonless DFU | `8E400001-F315-4F60-9FB8-838830DAEA50` | **never** |

Crux discovers only the first three services. `PodWrite` can be made for the unlock and the colour only, and
`PodProtocol.validate` checks every write again before it goes out; `testFirmwareUpdateCanNeverBeWritten` proves it.

## Finding a pod

A pod advertises manufacturer data that changes often. Crux takes an advertisement as a pod's when its manufacturer data
has at least 5 bytes and it lists the colour or tap service, or its name starts with "BlazePod" or "BP". It scans with
duplicates on, so each new advertisement is seen, and connects only on one less than 20 s old.

## Unlocking

Right after connecting, write 7 bytes to the UART RX characteristic: `73 65 61` ("sea") and a key, little-endian, from
the last 5 bytes of the advertisement's manufacturer data (with or without its 2-byte company id):

1. the first of the 5 bytes is an offset, the other 4 the data;
2. the polynomial is `0xEDB88321 + offset % 50`;
3. a CRC-32 of the 4 data bytes: start at `0xFFFFFFFF`, for each byte xor it in, then 8 times shift right and xor the
   polynomial when the bit shifted out was 1; at the end xor `0xFFFFFFFF`;
4. mix: `c += c << 3`, `c ^= c >> 11`, `c += c << 15` (32-bit).

| Manufacturer data | Unlock |
| --- | --- |
| `D7 09 5A 01 DE AD BE EF` | `73 65 61 03 48 60 B6` |
| `D7 09 5A 33 12 34 56 78` | `73 65 61 F2 BF 24 2E` |
| `D7 09 5A FF 00 00 00 00` | `73 65 61 18 16 25 69` |

## Colours

Three bytes, **green, blue, red**, and a fourth byte `01` for "turn off when tapped". `00 00 00` is off.

## Taps

8 bytes: the state (`00` tapped while off, `21` tapped while lit and stays lit, `25` tapped while lit and turned off), then
the milliseconds since the pod was lit (4 bytes, little-endian); the last 3 bytes are unknown.
