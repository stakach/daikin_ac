require "./spec_helper"

# Based on replies captured from BRP15B61 adapters, with some values changed to suit the specs
module AirBaseReplies
  CONTROL = "ret=OK,pow=1,mode=2,operate=2,bk_auto=2,stemp=24,dt1=21,dt2=24,f_rate=5,dfr1=5,dfr2=5,f_airside=0," \
            "airside1=0,airside2=0,f_auto=1,auto1=0,auto2=1,f_dir=0,dfd1=0,dfd2=0,filter_sign_info=0,cent=0,en_cent=0,remo=2"
  MODEL = "ret=OK,err=0,model=NOTSUPPORT,type=N,humd=0,s_humd=7,en_zone=8,en_linear_zone=1,en_filter_sign=1,acled=1," \
          "land=0,elec=0,temp=1,m_dtct=0,ac_dst=au,dmnd=0,en_temp_setting=1,en_frate=1,en_fdir=0,en_rtemp_a=0," \
          "en_spmode=0,en_ipw_sep=0,en_scdltmr=0,en_mompow=0,en_patrol=0,en_airside=0,en_quick_timer=1,en_auto=1," \
          "en_dry=1,en_common_zone=1,cool_l=16,cool_h=32,heat_l=16,heat_h=32,frate_steps=2,en_frate_auto=1"
  # Living;Lounge;Study;Bedroom 1;Bedroom 2;Bedroom 3; - ; -
  ZONE_NAMES = "%4c%69%76%69%6e%67%3b%4c%6f%75%6e%67%65%3b%53%74%75%64%79%3b%42%65%64%72%6f%6f%6d%20%31%3b" \
               "%42%65%64%72%6f%6f%6d%20%32%3b%42%65%64%72%6f%6f%6d%20%33%3b%20%20%20%20%20%20%20%2d%20%3b" \
               "%20%20%20%20%20%20%20%2d%20"
  ONOFF   = "1%3b1%3b1%3b0%3b0%3b0%3b0%3b0"
  COOLING = "26%3b26%3b26%3b23%3b23%3b23%3b23%3b23"
  HEATING = "24%3b24%3b26%3b24%3b26%3b26%3b26%3b26"
  ZONES   = "ret=OK,zone_name=#{ZONE_NAMES},zone_onoff=#{ONOFF}"

  def self.defaults : Hash(String, String)
    {
      "/skyfi/common/basic_info" => "ret=OK,type=aircon,reg=au,dst=1,ver=1_3_0,rev=4A,pow=0,err=0,location=0," \
                                    "name=%44%61%69%6b%69%6e%41%50%33%34%34%35%33,icon=0,adp_kind=3,led=1,en_setzone=1",
      "/skyfi/aircon/get_control_info" => CONTROL,
      "/skyfi/aircon/get_model_info"   => MODEL,
      "/skyfi/aircon/get_sensor_info"  => "ret=OK,err=0,htemp=22,otemp=-",
      "/skyfi/aircon/get_zone_setting" => "#{ZONES},lztemp_c=#{COOLING},lztemp_h=#{HEATING}",
      "/skyfi/aircon/set_control_info" => "ret=OK",
      "/skyfi/aircon/set_zone_setting" => "ret=OK",
    }
  end
end

private def with_air_base(changes = {} of String => String, &)
  replies = AirBaseReplies.defaults.merge(changes)
  requests = [] of HTTP::Request
  server = HTTP::Server.new do |context|
    requests << context.request
    context.response.print(replies[context.request.path]? || "ret=PARAM NG,msg=404 Not Found")
  end
  port = server.bind_tcp("127.0.0.1", 0).port
  spawn { server.listen }
  Fiber.yield
  begin
    yield DaikinAC::AirBase.new("127.0.0.1", port: port), requests
  ensure
    server.close
  end
end

private def control(reply : String) : DaikinAC::ControlInfo
  DaikinAC::ControlInfo.new(DaikinAC::Response.parse(reply), DaikinAC::Protocol::AirBase)
end

describe DaikinAC::AirBase do
  it "defaults to plain HTTP" do
    client = DaikinAC::AirBase.new("10.0.0.1")
    client.tls?.should be_false
    client.port.should eq 80
    client.uuid.should be_nil
  end

  it "reads the unit state" do
    with_air_base do |client, _|
      client.basic_info.name.should eq "DaikinAP34453"

      state = client.control_info
      state.power?.should be_true
      state.mode.should eq DaikinAC::Mode::Cool
      state.operating_mode.should eq DaikinAC::Mode::Cool
      state.target_temperature.should eq 24.0
      state.fan_rate.should eq DaikinAC::FanRate::Level5
      state.fan_auto?.should be_true
      state.airside?.should be_false

      client.sensor_info.inside_temperature.should eq 22.0
      client.sensor_info.outside_temperature.should be_nil

      model = client.model_info
      model.zone_count.should eq 8
      model.zone_temperatures_supported?.should be_true
      model.auto_mode_supported?.should be_true
      model.dry_mode_supported?.should be_true
      model.fan_rate_steps.should eq 2
      model.fan_auto_supported?.should be_true
      model.cooling_range.should eq 16.0..32.0
      model.heating_range.should eq 16.0..32.0
      model.fan_direction_supported?.should be_false
    end
  end

  it "sends the full parameter set, also when used as a Client" do
    with_air_base do |air_base, requests|
      clients = [air_base, DaikinAC::Client.new("10.0.0.1")] of DaikinAC::Client
      clients.first.target_temperature = 22.5
      requests.last.path.should eq "/skyfi/aircon/set_control_info"
      requests.last.query_params.to_h.should eq({
        "pow" => "1", "mode" => "2", "stemp" => "23", "shum" => "--", "f_rate" => "5", "f_auto" => "1",
        "f_airside" => "0", "f_dir" => "0", "lpw" => "",
      })

      clients.first.mode = DaikinAC::Mode::Heat
      requests.last.query_params["mode"].should eq "1"
      requests.last.query_params["stemp"].should eq "21"

      air_base.set(fan_rate: :auto, fan_auto: false)
      requests.last.query_params["f_rate"].should eq "0"
      requests.last.query_params["f_auto"].should eq "0"

      count = requests.size
      expect_raises(ArgumentError, /silence/) { air_base.fan_rate = DaikinAC::FanRate::Silence }
      requests[count..].map(&.path).should eq ["/skyfi/aircon/get_control_info"]
    end
  end

  it "ignores set points the unit hasn't remembered" do
    # dt2=0 until the unit has first been used for cooling
    heating = control("ret=OK,pow=1,mode=1,operate=1,stemp=20,dt1=20,dt2=0,f_rate=0,f_airside=1,f_auto=0,f_dir=0")
    DaikinAC::AirBase.control_params(heating, mode: :cool)["stemp"].should eq "20"
    DaikinAC::AirBase.control_params(heating, mode: :auto)["stemp"].should eq "20"

    unset = control("ret=OK,pow=1,mode=0,stemp=M,f_rate=1,f_dir=0")
    DaikinAC::AirBase.control_params(unset, mode: :cool)["stemp"].should eq "25"
  end

  it "leaves airside mode only when a fan rate is chosen" do
    airside = control("ret=OK,pow=1,mode=1,stemp=20,f_rate=1,f_airside=1,f_auto=0,f_dir=0")
    DaikinAC::AirBase.control_params(airside, power: false)["f_airside"].should eq "1"
    DaikinAC::AirBase.control_params(airside, fan_rate: :level3)["f_airside"].should eq "0"
  end

  it "lists the zones in use" do
    with_air_base do |client, requests|
      zones = client.zones
      zones.map(&.name).should eq ["Living", "Lounge", "Study", "Bedroom 1", "Bedroom 2", "Bedroom 3"]
      zones.map(&.on?).should eq [true, true, true, false, false, false]
      zones[3].should eq DaikinAC::Zone.new(4, "Bedroom 1", false, 23.0, 24.0)

      client.zones
      requests.count(&.path.ends_with?("get_model_info")).should eq 1
    end

    with_air_base({"/skyfi/aircon/get_model_info" => "ret=OK,en_zone=2"}) do |client, _|
      client.zones.map(&.number).should eq [1, 2]
    end

    with_air_base({"/skyfi/aircon/get_model_info" => "ret=OK,en_zone=0"}) do |client, _|
      client.zones.should be_empty
    end
  end

  it "changes one zone and returns everything else exactly as received" do
    with_air_base do |client, requests|
      client.set_zone(4, on: true)
      requests.last.resource.should eq "/skyfi/aircon/set_zone_setting?zone_name=#{AirBaseReplies::ZONE_NAMES}" \
                                       "&zone_onoff=1%3b1%3b1%3b1%3b0%3b0%3b0%3b0" \
                                       "&lztemp_c=#{AirBaseReplies::COOLING}&lztemp_h=#{AirBaseReplies::HEATING}"

      client.set_zone(1, cooling_temperature: 24.6, heating_temperature: 20.0)
      requests.last.resource.should end_with "&zone_onoff=#{AirBaseReplies::ONOFF}" \
                                             "&lztemp_c=25%3b26%3b26%3b23%3b23%3b23%3b23%3b23" \
                                             "&lztemp_h=20%3b24%3b26%3b24%3b26%3b26%3b26%3b26"
    end
  end

  it "refuses zone changes the unit can't make" do
    with_air_base({"/skyfi/aircon/get_zone_setting" => AirBaseReplies::ZONES}) do |client, requests|
      client.zones.first.cooling_temperature.should be_nil
      [0, 7, 9].each do |number|
        expect_raises(ArgumentError, /not in use/) { client.set_zone(number, on: true) }
      end
      expect_raises(ArgumentError, /no set point/) { client.set_zone(1, cooling_temperature: 24.0) }
      requests.none?(&.path.ends_with?("set_zone_setting")).should be_true

      client.set_zone(1, on: false)
      requests.last.query_params.has_key?("lztemp_c").should be_false
    end
  end

  it "doesn't lose changes made to zones at the same time" do
    states = "0%3b0%3b0"
    server = HTTP::Server.new do |context|
      case context.request.path
      when .ends_with?("get_model_info") then context.response.print "ret=OK,en_zone=3"
      when .ends_with?("get_zone_setting")
        reply = "ret=OK,zone_name=A%3bB%3bC,zone_onoff=#{states}"
        sleep 5.milliseconds
        context.response.print reply
      else
        states = context.request.query_params["zone_onoff"].gsub(";", "%3b")
        context.response.print "ret=OK"
      end
    end
    port = server.bind_tcp("127.0.0.1", 0).port
    spawn { server.listen }

    client = DaikinAC::AirBase.new("127.0.0.1", port: port)
    done = Channel(Exception?).new
    3.times do |index|
      spawn do
        client.set_zone(index + 1, on: true)
        done.send nil
      rescue error
        done.send error
      end
    end
    3.times { done.receive.should be_nil }
    states.should eq "1%3b1%3b1"
  ensure
    server.try &.close
  end

  it "raises for endpoints the adapter doesn't have" do
    with_air_base do |client, _|
      expect_raises(DaikinAC::ResponseError, %r{/skyfi/aircon/get_week_power failed with ret=PARAM NG}) { client.week_power }
    end
  end
end

describe DaikinAC::Protocol do
  it "round trips AirBase codes" do
    protocol = DaikinAC::Protocol::AirBase
    {"0" => DaikinAC::Mode::Fan, "1" => DaikinAC::Mode::Heat, "2" => DaikinAC::Mode::Cool,
     "3" => DaikinAC::Mode::Auto, "7" => DaikinAC::Mode::Dry}.each do |code, mode|
      DaikinAC::Mode.from_code(code, protocol).should eq mode
      mode.code(protocol).should eq code
    end
    ("0".."5").each { |code| DaikinAC::FanRate.from_code(code, protocol).code(protocol).should eq code }
    expect_raises(ArgumentError) { DaikinAC::Mode.from_code("4", protocol) }
    expect_raises(ArgumentError) { DaikinAC::FanRate.from_code("A", protocol) }
  end
end
