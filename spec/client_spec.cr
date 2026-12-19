require "./spec_helper"

describe DaikinAC::Client do
  it "selects the transport from the options" do
    DaikinAC::Client.new("10.0.0.1").tls?.should be_false
    DaikinAC::Client.new("10.0.0.1").port.should eq 80

    client = DaikinAC::Client.new("10.0.0.1", key: "0123456789012")
    client.tls?.should be_true
    client.port.should eq 443
    client.uuid.try(&.size).should eq 32

    DaikinAC::Client.new("10.0.0.1", uuid: "7B9C9A47-C9C6-4EE1-9063-848E67CC7EDD").uuid.should eq "7b9c9a47c9c64ee19063848e67cc7edd"
  end

  it "connects to adapters without secure renegotiation by default" do
    options = DaikinAC::Client.default_tls_context.options
    expected = OpenSSL::SSL::Options::LEGACY_SERVER_CONNECT | OpenSSL::SSL::Options::NO_TLS_V1_3
    (options & expected).should eq expected
  end

  it "reads the unit state" do
    with_adapter do |adapter|
      client = adapter.client

      info = client.basic_info
      info.name.should eq "DaikinAP02547"
      info.firmware_version.should eq "1.20.0"
      info.mac.should eq "CCC530A4BCA6"
      info.power?.should be_true

      control = client.control_info
      control.power?.should be_true
      control.mode.should eq DaikinAC::Mode::Cool
      control.target_temperature.should eq 18.0
      control.fan_rate.should eq DaikinAC::FanRate::Silence
      control.fan_direction.should eq DaikinAC::FanDirection::Stop
      control.special_modes.should be_empty

      sensors = client.sensor_info
      sensors.inside_temperature.should eq 24.0
      sensors.inside_humidity.should be_nil
      sensors.outside_temperature.should eq 34.0
      sensors.compressor_frequency.should eq 66

      model = client.model_info
      model.model.should eq "132B"
      model.supported_fan_directions.should eq DaikinAC::FanDirection::Both
      model.special_modes_supported?.should be_false
      model.separate_energy_reporting?.should be_false

      client.week_power.daily_watt_hours.last.should eq 3400
      client.year_power.this_year.last.should eq 3
      client.day_power.today_kwh.should eq 1.0
      client.day_power.yesterday_kwh.should eq 0.2
    end
  end

  it "sends the full parameter set when changing a setting" do
    with_adapter do |adapter|
      adapter.client.set(target_temperature: 21.3, fan_rate: :auto)

      request = adapter.requests.last
      request.path.should eq "/aircon/set_control_info"
      request.query_params.to_h.should eq({
        "pow" => "1", "mode" => "3", "stemp" => "21.5", "shum" => "0", "f_rate" => "A", "f_dir" => "0",
      })
    end
  end

  it "uses the remembered settings when only the mode changes" do
    with_adapter do |adapter|
      adapter.client.mode = DaikinAC::Mode::Heat
      adapter.requests.last.query_params["stemp"].should eq "25.0"

      adapter.client.mode = DaikinAC::Mode::Dry
      adapter.requests.last.query_params["stemp"].should eq "M"
      adapter.requests.last.query_params["shum"].should eq "50"

      adapter.client.power_off
      adapter.requests.last.query_params["pow"].should eq "0"
    end
  end

  it "fills unset values when switching from fan to a mode with a set point" do
    with_adapter do |adapter|
      adapter.control = "ret=OK,pow=1,mode=6,stemp=--,shum=--,f_rate=A,f_dir=3"
      adapter.client.set(mode: :cool)
      params = adapter.requests.last.query_params
      params["stemp"].should eq "25.0"
      params["shum"].should eq "0"
      params["f_dir"].should eq "3"
    end
  end

  it "registers automatically when the adapter refuses the uuid" do
    with_adapter do |adapter|
      adapter.require_registration = true
      client = adapter.client(key: "0123456789012")

      client.sensor_info.inside_temperature.should eq 24.0
      adapter.registered.to_a.should eq [client.uuid]
      adapter.requests.map(&.path).should eq ["/aircon/get_sensor_info", "/common/register_terminal", "/aircon/get_sensor_info"]
    end
  end

  it "raises an authentication error without a valid key" do
    with_adapter do |adapter|
      adapter.require_registration = true
      expect_raises(DaikinAC::AuthenticationError) { adapter.client.sensor_info }
      expect_raises(DaikinAC::AuthenticationError) { adapter.client(key: "bad").sensor_info }
    end
  end

  it "raises on adapter failures" do
    with_adapter do |adapter|
      client = adapter.client
      error = expect_raises(DaikinAC::ResponseError, /PARAM NG \(404 Not Found\)/) { client.request("/aircon/get_scdltimer") }
      error.ret.should eq "PARAM NG"

      expect_raises(DaikinAC::ResponseError, /ADV_NG/) { client.set_special_mode(:powerful, true) }
      adapter.requests.last.query_params.to_h.should eq({"set_spmode" => "1", "spmode_kind" => "1"})

      expect_raises(DaikinAC::HTTPError, /404/) { client.request("/missing") }
    end
  end
end

describe "DaikinAC::Client after a broken reply" do
  it "raises ConnectionError for a reply that isn't HTTP, then reconnects" do
    server = TCPServer.new("127.0.0.1", 0)
    replies = Channel(String).new(2)
    replies.send "garbage from a half reset connection\r\n\r\n"
    replies.send "HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\nret=OK"
    spawn do
      2.times do
        client = server.accept? || break
        client.gets("\r\n\r\n")
        client.print replies.receive
        client.close
      end
    end

    client = DaikinAC::Client.new("127.0.0.1", tls: false, port: server.local_address.port)
    expect_raises(DaikinAC::ConnectionError, /sent an invalid reply: /) do
      client.request("/common/basic_info")
    end
    client.request("/common/basic_info").ok?.should be_true
  ensure
    server.try &.close
  end
end
