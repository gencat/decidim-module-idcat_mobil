# frozen_string_literal: true

require "active_support/all"
require "active_support/testing/time_helpers"
require_relative "../../../../lib/decidim/valid/authentication"

describe Decidim::Valid::Authentication do
  include ActiveSupport::Testing::TimeHelpers

  let(:raw_data) do
    {
      provider: "idcat_mobil", uid: "example-uid",
      extra: { method: "certificat", status: "ok" }
    }
  end

  describe ".valid?" do
    it "accepts both documented methods through the same provider" do
      %w(idcatmobil certificat).each do |method|
        expect(described_class.valid?(raw_data.deep_merge(extra: { method: }))).to be(true)
      end
    end

    it "rejects absent evidence without synthesizing success" do
      expect(described_class.valid?(described_class.raw_data({}))).to be(false)
    end

    it "rejects unsupported methods and unsuccessful results" do
      expect(described_class.valid?(raw_data.deep_merge(extra: { method: "other_certificate" }))).to be(false)
      expect(described_class.valid?(raw_data.deep_merge(extra: { status: "ko" }))).to be(false)
    end

    it "rejects another provider and a missing identity" do
      expect(described_class.valid?(raw_data.merge(provider: "other"))).to be(false)
      expect(described_class.valid?(raw_data.except(:uid))).to be(false)
    end
  end

  describe ".certificate?" do
    it "does not treat a mobile authentication or failed certificate as certificate proof" do
      expect(described_class.certificate?(raw_data.deep_merge(extra: { method: "idcatmobil" }))).to be(false)
      expect(described_class.certificate?(raw_data.deep_merge(extra: { status: "ko" }))).to be(false)
    end
  end

  describe ".payload" do
    it "retains verification evidence but excludes credentials and unrelated contact information" do
      data = {
        user_id: 1, identity_id: 2, provider: "idcat_mobil", uid: "example-uid",
        email: "private@example.org",
        raw_data: raw_data.merge(info: { email: "private@example.org" }, credentials: { token: "not-for-storage" })
      }

      expect(described_class.payload(data.deep_stringify_keys)).to eq(
        user_id: 1, identity_id: 2, provider: "idcat_mobil", uid: "example-uid", raw_data:
      )
    end

    it "preserves missing or failed status rather than manufacturing ok" do
      expect(described_class.payload(raw_data: { extra: { status: "ko" } }).dig(:raw_data, :extra, :status)).to eq("ko")
      expect(described_class.payload(raw_data: {}).dig(:raw_data, :extra)).to eq({})
    end
  end

  describe ".fresh?" do
    around { |example| travel_to(Time.utc(2026, 12, 10, 12)) { example.run } }

    it "accepts evidence just before the thirty-minute boundary" do
      expect(described_class.fresh?(30.minutes.ago.to_i + 1)).to be(true)
    end

    it "rejects evidence at and after the thirty-minute boundary" do
      expect(described_class.fresh?(30.minutes.ago.to_i)).to be(false)
      expect(described_class.fresh?(31.minutes.ago.to_i)).to be(false)
    end

    it "rejects future or malformed timestamps" do
      [1.second.from_now.to_i, nil, "invalid", Time.current.to_i.to_s].each do |timestamp|
        expect(described_class.fresh?(timestamp)).to be(false)
      end
    end
  end
end
