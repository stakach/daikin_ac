# Daikin AC

[![CI](https://github.com/stakach/daikin_ac/actions/workflows/CI.yml/badge.svg)](https://github.com/stakach/daikin_ac/actions/workflows/CI.yml)

Local network control of Daikin air conditioners via their Wi-Fi adapter, for Crystal lang.

Supports the BRP069 series adapters (plain HTTP) and the newer BRP072C series
adapters (HTTPS, with a registered client UUID), as well as the BRP15B61
"AirBase" adapter used with ducted systems, including zones. The protocol follows
[homebridge-daikin-local](https://github.com/cbrandlehner/homebridge-daikin-local).

## Installation

1. Add the dependency to your `shard.yml`:

   ```yaml
   dependencies:
     daikin_ac:
       github: stakach/daikin_ac
   ```

2. Run `shards install`

## Usage

```crystal
require "daikin_ac"

# BRP069 and older adapters: plain HTTP, no authentication
client = DaikinAC::Client.new("192.168.1.50")

# BRP072C and newer adapters: HTTPS, pass the 13 digit key from the adapter sticker
client = DaikinAC::Client.new("192.168.1.51", key: "0123456789012")
```

With a `key` the client generates a UUID and registers it with the adapter
whenever the adapter answers `403 Forbidden`, which also covers registrations
lost to a power cut. To reuse the same registration later, store `client.uuid`
and pass it back:

```crystal
client = DaikinAC::Client.new("192.168.1.51", key: "0123456789012", uuid: stored_uuid)
client.register # explicit registration, returns the uuid
```

### Reading state

```crystal
control = client.control_info
control.power?             # => true
control.mode               # => DaikinAC::Mode::Cool
control.target_temperature # => 22.0
control.fan_rate           # => DaikinAC::FanRate::Auto
control.fan_direction      # => DaikinAC::FanDirection::Vertical
control.special_modes      # => [DaikinAC::SpecialMode::Econo]

sensors = client.sensor_info
sensors.inside_temperature   # => 24.0
sensors.inside_humidity      # => nil (no humidity sensor)
sensors.outside_temperature  # => 33.0
sensors.compressor_frequency # => 66

info = client.basic_info
info.name             # => "Living room"
info.mac              # => "CCC530A4BCA6"
info.firmware_version # => "1.20.0"

model = client.model_info
model.supported_fan_directions # => DaikinAC::FanDirection::Both
model.special_modes_supported? # => false

client.week_power.daily_watt_hours # => [0, 0, 0, 0, 0, 1200, 3400], today last
client.year_power.this_year        # => monthly use in kWh, January first

# units where model.separate_energy_reporting? is true
client.day_power.today_kwh # => 3.4
```

Every model exposes the parsed response as `raw` for fields not covered above.

### Changing settings

`set` changes any combination of settings and keeps the rest as they are.
When only the mode changes, the unit's remembered set point for that mode is used.

```crystal
client.set(power: true, mode: :cool, target_temperature: 22.5)
client.set(fan_rate: :silence, fan_direction: :vertical)

client.power_off
client.power_on
client.mode = DaikinAC::Mode::Heat
client.target_temperature = 21.0 # rounded to the nearest 0.5°C
client.fan_rate = DaikinAC::FanRate::Level3
client.fan_direction = DaikinAC::FanDirection::Both

# on units with model_info.special_modes_supported?
client.set_special_mode(:powerful, true)
```

| `Mode` | `FanRate` | `FanDirection` | `SpecialMode` |
| ------ | --------- | -------------- | ------------- |
| `Auto`, `Dry`, `Cool`, `Heat`, `Fan` | `Auto`, `Silence`, `Level1`..`Level5` | `Stop`, `Vertical`, `Horizontal`, `Both` | `Powerful`, `Econo`, `Streamer` |

### Ducted systems

Ducted systems with a BRP15B61 (AirBase) adapter use `DaikinAC::AirBase`, a
`Client` with the same methods plus zones. No key is needed.

```crystal
client = DaikinAC::AirBase.new("192.168.1.52")
client.set(power: true, mode: :cool, target_temperature: 23.0) # rounded to the nearest 1°C
client.control_info.operating_mode # => DaikinAC::Mode::Cool, what auto mode is doing

client.zones # => [DaikinAC::Zone(@number=1, @name="Living", @on=true, ...), ...]
client.set_zone(1, on: true)

# on units with model_info.zone_temperatures_supported?
client.set_zone(1, cooling_temperature: 23.0, heating_temperature: 20.0)
```

What differs from split systems:

* `FanRate` `Level1`, `Level3` and `Level5` are low, medium and high. There is no `Silence`.
* `fan_auto` is separate from `FanRate::Auto`: the fan runs at the chosen speed but
  stops once the set point is reached. Change it with `client.set(fan_auto: true)`.
* `model_info` also reports `zone_count`, `auto_mode_supported?`, `dry_mode_supported?`,
  `fan_rate_steps`, `fan_auto_supported?`, `cooling_range` and `heating_range`.
* There is no energy use, and no special modes.
* The adapter accepts closing every zone, so check what your ductwork allows.

The older SkyFi adapter (BRP15A61), which uses a password and port 2000, speaks an
unrelated protocol and isn't supported.

### Errors

All errors inherit from `DaikinAC::Error`:

* `AuthenticationError`: the adapter answered `403`, the UUID isn't registered and no valid key is available
* `ResponseError`: the adapter reported a failure such as `ret=PARAM NG`, see `#ret`
* `HTTPError`: any other unexpected HTTP status

Network failures raise the usual `IO::Error` / `Socket::Error`.

### Performance

The adapters close the connection after every response, so each call costs a
TLS handshake on HTTPS adapters. The default TLS context limits the
connection to TLS 1.2 and prefers RSA key exchange, which brings a request
from around 1 second to around 0.6 seconds. The adapter certificate is
self-signed and is not verified. It also connects to older adapter firmware
that doesn't support secure renegotiation, which OpenSSL 3 refuses by
default. Pass `tls_context:` to use your own.

`set` reads the current settings before writing, so it makes two requests.

A client serialises its requests and can be shared between fibers.

## Development

```sh
shards install
crystal spec
mkdir -p bin && crystal build -o bin/ameba lib/ameba/bin/ameba.cr && ./bin/ameba
crystal tool format --check
```

The specs run against an in-process fake adapter. To also run read-only
checks plus a no-op write against a real unit:

```sh
DAIKIN_HOST=192.168.1.51 DAIKIN_KEY=0123456789012 crystal spec
DAIKIN_HOST=192.168.1.52 DAIKIN_AIRBASE=1 crystal spec # ducted
```

`examples/status.cr` prints the state of a unit:

```sh
crystal run examples/status.cr -- 192.168.1.51 0123456789012
crystal run examples/status.cr -- 192.168.1.52 airbase
```

## Contributing

1. Fork it (<https://github.com/stakach/daikin_ac/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## Contributors

- [Stephen von Takach](https://github.com/stakach) - creator and maintainer
