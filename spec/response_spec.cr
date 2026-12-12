require "./spec_helper"

describe DaikinAC::Response do
  it "parses key value pairs" do
    response = DaikinAC::Response.parse("ret=OK,htemp=24.0,hhum=-,method=home only,id=\n")
    response.ok?.should be_true
    response["method"].should eq "home only"
    response["id"].should eq ""
    response.float?("htemp").should eq 24.0
    response.float?("hhum").should be_nil
    response.float?("missing").should be_nil
  end

  it "reports failures" do
    response = DaikinAC::Response.parse("ret=PARAM NG,msg=404 Not Found")
    response.ok?.should be_false
    response.ret.should eq "PARAM NG"
  end

  it "decodes escaped values and lists" do
    response = DaikinAC::Response.parse("name=%44%61%69%6b%69%6e,datas=1/2/3")
    response.decoded?("name").should eq "Daikin"
    response.list("datas").should eq [1, 2, 3]
    response.list("missing").should eq [] of Int32
  end

  it "round trips to a string" do
    DaikinAC::Response.parse("ret=OK,pow=1").to_s.should eq "ret=OK,pow=1"
  end
end

describe DaikinAC::Mode do
  it "maps all auto codes to auto" do
    %w[0 1 7].each { |code| DaikinAC::Mode.from_code(code).should eq DaikinAC::Mode::Auto }
    DaikinAC::Mode.from_code("4").should eq DaikinAC::Mode::Heat
    expect_raises(ArgumentError) { DaikinAC::Mode.from_code("9") }
  end
end

describe DaikinAC::FanRate do
  it "round trips codes" do
    DaikinAC::FanRate.each do |rate|
      DaikinAC::FanRate.from_code(rate.code).should eq rate
    end
    DaikinAC::FanRate::Level1.code.should eq "3"
  end
end

describe DaikinAC::SpecialMode do
  it "parses the adv field" do
    DaikinAC::SpecialMode.parse_adv("").should be_empty
    DaikinAC::SpecialMode.parse_adv("2/13").should eq [DaikinAC::SpecialMode::Powerful, DaikinAC::SpecialMode::Streamer]
    DaikinAC::SpecialMode.parse_adv("12").should eq [DaikinAC::SpecialMode::Econo]
  end
end
