# frozen_string_literal: true

require "spec_helper"

module Decidim::Valid
  describe OnOmniauthRegistrationListener do
    subject { OnOmniauthRegistrationListener }

    let(:raw_data) { { extra: { method: "certificat", status: "ok" } } }
    let(:data) do
      { provider:, uid: "00000000T", raw_data: }
    end

    describe ".on_omniauth_registration" do
      context "when it is an IdCat mòbil registration" do
        let(:provider) { "idcat_mobil" }

        it "enqueues VerificationJob notifying failures" do
          expect(Decidim::Valid::VerificationJob).to receive(:perform_later).with(data)

          subject.on_omniauth_registration(data)
        end
      end

      context "when it is not an IdCat mòbil registration" do
        let(:provider) { "facebook" }

        it "does not enqueue VerificationJob" do
          expect(Decidim::Valid::VerificationJob).not_to receive(:perform_later)

          subject.on_omniauth_registration(data)
        end
      end
    end

    describe ".on_omniauth_login" do
      context "when it is an IdCat mòbil login" do
        let(:provider) { "idcat_mobil" }

        it "enqueues VerificationJob without notifying failures" do
          expect(Decidim::Valid::VerificationJob).to receive(:perform_later).with(data, notify_invalid: false)

          subject.on_omniauth_login(data)
        end
      end

      context "when it is not an IdCat mòbil login" do
        let(:provider) { "facebook" }

        it "does not enqueue VerificationJob" do
          expect(Decidim::Valid::VerificationJob).not_to receive(:perform_later)

          subject.on_omniauth_login(data)
        end
      end
    end

    describe "subscriptions" do
      let(:provider) { "idcat_mobil" }

      it "listens to the decidim.user.omniauth_registration event" do
        expect(subject).to receive(:on_omniauth_registration).with(data)

        ActiveSupport::Notifications.publish("decidim.user.omniauth_registration", data)
      end

      it "listens to the decidim.user.omniauth_login event" do
        expect(subject).to receive(:on_omniauth_login).with(data)

        ActiveSupport::Notifications.publish("decidim.user.omniauth_login", data)
      end
    end
  end
end
