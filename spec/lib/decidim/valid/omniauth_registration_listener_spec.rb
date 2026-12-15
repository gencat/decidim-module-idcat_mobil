# frozen_string_literal: true

require "spec_helper"

module Decidim::Valid
  describe OnOmniauthRegistrationListener do
    subject { OnOmniauthRegistrationListener }
    describe "when omniauth_registration event is notified" do
      let(:raw_data) do
        {
          provider: "idcat_mobil", uid: "example-uid",
          extra: { method: "certificat", status: "ok" }, credentials: { token: "not-for-storage" }
        }
      end
      let(:data) do
        { user_id: 1, identity_id: 2, uid: "example-uid", provider:, raw_data: }
      end

      context "when it is an IdCat mòbil registration" do
        let(:provider) { "idcat_mobil" }

        it "enqueues VerificationJob" do
          expect(Decidim::Valid::VerificationJob).to receive(:perform_later)
            .with(Decidim::Valid::Authentication.payload(data))

          subject.on_omniauth_registration(data)
        end
      end

      context "when it is not and IdCat mòbil registration" do
        let(:provider) { "decidim" }

        it "does not enqueues VerificationJob" do
          expect(Decidim::Valid::VerificationJob).not_to receive(:perform_later)

          subject.on_omniauth_registration(data)
        end

        %w(decidim.user.omniauth_registration decidim.user.omniauth_login).each do |event_name|
          it "subscribes to #{event_name}" do
            data = {
              user_id: 1, identity_id: 2, uid: "example-uid", provider: "idcat_mobil",
              raw_data: { provider: "idcat_mobil", uid: "example-uid", extra: { method: "certificat", status: "ok" } }
            }
            expect(Decidim::Valid::VerificationJob).to receive(:perform_later)
              .with(Decidim::Valid::Authentication.payload(data))

            ActiveSupport::Notifications.publish(event_name, data)
          end
        end
      end
    end
  end
end
