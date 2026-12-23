require "./spec_helper"

# Read only checks against a real adapter, run with:
# DAIKIN_HOST=192.168.1.50 DAIKIN_KEY=0123456789012 crystal spec
# DAIKIN_HOST=192.168.1.52 DAIKIN_AIRBASE=1 crystal spec
if host = ENV["DAIKIN_HOST"]?
  describe "live adapter #{host}" do
    client = if ENV["DAIKIN_AIRBASE"]? == "1"
               DaikinAC::AirBase.new(host)
             else
               DaikinAC::Client.new(host, key: ENV["DAIKIN_KEY"]?, uuid: ENV["DAIKIN_UUID"]?)
             end

    it "reads the unit state" do
      client.basic_info.type.should eq "aircon"
      control = client.control_info
      control.mode.should be_a(DaikinAC::Mode)
      control.fan_rate.should be_a(DaikinAC::FanRate)
      client.sensor_info.inside_temperature.should_not be_nil
      client.model_info.model.should_not be_nil
    end

    it "writes back the current settings unchanged" do
      before = client.control_info
      client.set(power: before.power?)
      after = client.control_info
      after.power?.should eq before.power?
      after.mode.should eq before.mode
      after.target_temperature.should eq before.target_temperature
    end

    if client.is_a?(DaikinAC::AirBase)
      it "writes back a zone unchanged" do
        before = client.zones
        if zone = before.first?
          client.set_zone(zone.number, on: zone.on?)
          client.zones.should eq before
        end
      end
    end
  end
end
