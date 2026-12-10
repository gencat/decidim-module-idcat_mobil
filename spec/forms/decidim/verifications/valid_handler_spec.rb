# frozen_string_literal: true

require "spec_helper"

module Decidim::Verifications
  describe ValidHandler do
    subject(:handler) { Decidim::AuthorizationHandler.handler_for("valid", oauth_data:) }

    let(:organization) { create(:organization, available_authorizations: ["valid"]) }
    let(:user) { create(:user, :confirmed, organization:) }
    let(:method) { "idcatmobil" }
    let(:status) { "ok" }
    let(:oauth_data) do
      {
        user_id: user.id,
        uid: "00000000T",
        raw_data: { extra: { method:, status: } }
      }
    end

    it "is named as the registered workflow" do
      expect(handler.handler_name).to eq("valid")
    end

    context "when the method is idcatmobil" do
      it { is_expected.to be_valid }
    end

    context "when the method is certificat" do
      let(:method) { "certificat" }

      it { is_expected.to be_valid }
    end

    context "when the method is not accepted" do
      let(:method) { "other" }

      it { is_expected.not_to be_valid }
    end

    context "when the accepted methods are configured" do
      let(:method) { "certificat" }

      before { allow(Decidim::Valid).to receive(:accepted_methods).and_return(%w(idcatmobil)) }

      it { is_expected.not_to be_valid }
    end

    context "when the status is not ok" do
      let(:status) { "ko" }

      it { is_expected.not_to be_valid }
    end

    context "when there is no raw_data (e.g. lost in the complete your profile form)" do
      let(:oauth_data) { { user_id: user.id, uid: "00000000T", raw_data: {} } }

      it { is_expected.not_to be_valid }
    end

    describe "authorization" do
      before { Decidim::Verifications::AuthorizeUser.call(handler, organization) }

      it "is found by the workflow name, as the permissions do" do
        authorization = Decidim::Verifications::Authorizations.new(organization:, user:, name: "valid").first

        expect(authorization).to be_granted
        expect(authorization.unique_id).to eq("00000000T")
      end
    end
  end
end
