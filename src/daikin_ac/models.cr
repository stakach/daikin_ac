module DaikinAC
  # Adapter and unit details from `/common/basic_info`
  struct BasicInfo
    getter raw : Response

    def initialize(@raw : Response)
    end

    # The unit's display name
    def name : String?
      raw.decoded?("name")
    end

    # MAC address of the adapter, upper case without separators
    def mac : String?
      raw["mac"]?
    end

    # Firmware version, e.g. `1.20.0`
    def firmware_version : String?
      raw["ver"]?.try &.tr("_", ".")
    end

    # Device type, normally `aircon`
    def type : String?
      raw["type"]?
    end

    def power? : Bool
      raw.bool("pow")
    end

    def error_code : Int32?
      raw.int?("err")
    end

    def region : String?
      raw["reg"]?
    end

    def ssid : String?
      raw["ssid"]?
    end

    def led? : Bool
      raw.bool("led")
    end

    # Adapter hardware kind (`adp_kind`)
    def adapter_kind : Int32?
      raw.int?("adp_kind")
    end

    # Protocol version (`pv`)
    def protocol_version : String?
      raw["pv"]?
    end
  end

  # Current settings from `/aircon/get_control_info`
  struct ControlInfo
    getter raw : Response

    def initialize(@raw : Response)
    end

    def power? : Bool
      raw.bool("pow")
    end

    def mode : Mode
      Mode.from_code(raw["mode"])
    end

    # Target temperature in °C, `nil` in modes without one (fan, dry)
    def target_temperature : Float64?
      raw.float?("stemp")
    end

    # Target humidity in %, `nil` when not applicable
    def target_humidity : Float64?
      raw.float?("shum")
    end

    def fan_rate : FanRate
      FanRate.from_code(raw["f_rate"])
    end

    def fan_direction : FanDirection
      FanDirection.from_code(raw["f_dir"])
    end

    # Active special modes (powerful, econo, streamer)
    def special_modes : Array(SpecialMode)
      SpecialMode.parse_adv(raw["adv"]?)
    end

    def powerful? : Bool
      special_modes.includes?(SpecialMode::Powerful)
    end

    def econo? : Bool
      special_modes.includes?(SpecialMode::Econo)
    end

    def streamer? : Bool
      special_modes.includes?(SpecialMode::Streamer)
    end

    # The target temperature the unit remembers for *mode* (`dtN`), as sent to the adapter
    def remembered_temperature(mode : Mode) : String?
      raw["dt#{mode.code}"]?
    end

    # The target humidity the unit remembers for *mode* (`dhN`), as sent to the adapter
    def remembered_humidity(mode : Mode) : String?
      raw["dh#{mode.code}"]?
    end
  end

  # Readings from `/aircon/get_sensor_info`
  struct SensorInfo
    getter raw : Response

    def initialize(@raw : Response)
    end

    # Indoor temperature in °C
    def inside_temperature : Float64?
      raw.float?("htemp")
    end

    # Indoor relative humidity in %, `nil` when the unit has no humidity sensor
    def inside_humidity : Float64?
      raw.float?("hhum")
    end

    # Outdoor temperature in °C, `nil` when unavailable (often while the unit is off)
    def outside_temperature : Float64?
      raw.float?("otemp")
    end

    # Compressor frequency in Hz
    def compressor_frequency : Int32?
      raw.int?("cmpfreq")
    end

    def error_code : Int32?
      raw.int?("err")
    end
  end

  # Capabilities from `/aircon/get_model_info`
  struct ModelInfo
    getter raw : Response

    def initialize(@raw : Response)
    end

    def model : String?
      raw["model"]?
    end

    def fan_rate_supported? : Bool
      raw.bool("en_frate")
    end

    def fan_direction_supported? : Bool
      raw.bool("en_fdir")
    end

    # The swing directions the unit supports (`s_fdir` bit field)
    def supported_fan_directions : FanDirection
      FanDirection.from_value?(raw.int?("s_fdir") || 0) || FanDirection::Stop
    end

    def humidity_supported? : Bool
      raw.bool("humd")
    end

    # Whether `Client#set_special_mode` is available
    def special_modes_supported? : Bool
      raw.bool("en_spmode")
    end

    # Whether the unit reports energy use split by heating and cooling (`Client#day_power`)
    def separate_energy_reporting? : Bool
      raw.bool("en_ipw_sep")
    end
  end

  # Energy use from `/aircon/get_week_power`
  struct WeekPower
    getter raw : Response

    def initialize(@raw : Response)
    end

    # Run time today, in minutes
    def today_runtime : Int32?
      raw.int?("today_runtime")
    end

    # Energy used per day in Wh, oldest first, the last entry is today
    def daily_watt_hours : Array(Int32)
      raw.list("datas")
    end
  end

  # Energy use from `/aircon/get_year_power`
  struct YearPower
    getter raw : Response

    def initialize(@raw : Response)
    end

    # Energy used per month this year in kWh, January first
    def this_year : Array(Int32)
      raw.list("this_year")
    end

    # Energy used per month last year in kWh, January first
    def previous_year : Array(Int32)
      raw.list("previous_year")
    end
  end

  # Hourly energy use from `/aircon/get_day_power_ex`, in 0.1 kWh units per hour.
  #
  # Only populated on units where `ModelInfo#separate_energy_reporting?` is `true`.
  struct DayPower
    getter raw : Response

    def initialize(@raw : Response)
    end

    def today_cooling : Array(Int32)
      raw.list("curr_day_cool")
    end

    def today_heating : Array(Int32)
      raw.list("curr_day_heat")
    end

    def yesterday_cooling : Array(Int32)
      raw.list("prev_1day_cool")
    end

    def yesterday_heating : Array(Int32)
      raw.list("prev_1day_heat")
    end

    # Total energy used today in kWh
    def today_kwh : Float64
      (today_cooling.sum + today_heating.sum) / 10.0
    end

    # Total energy used yesterday in kWh
    def yesterday_kwh : Float64
      (yesterday_cooling.sum + yesterday_heating.sum) / 10.0
    end
  end
end
