# frozen_string_literal: true

require "spec_helper"

module Decidim::Valid
  describe VerificationJob do
    let!(:organization) { create(:organization, host: "#{SecureRandom.hex(10)}.example.com") }
    let!(:user) { create(:user, organization:) }
    let!(:identity) { create(:identity, provider: "idcat_mobil", user:) }

    let(:oauth_data) do
      {
        user_id: user.id,
        identity_id: identity.id,
        provider: "idcat_mobil",
        uid: "00000000K",
        email: user.email,
        name: "Alice",
        nickname: "alice",
        avatar_url: nil,
        raw_data: {
          provider: :idcat_mobil,
          uid: "00000000K",
          info: {
            email: user.email,
            name: "Alice",
            prefix: "0034",
            phone: "972972972",
            surname1: "COOPER",
            surname2: "IRON",
            surnames: "COOPER IRON",
            country_code: "ES"
          },
          credentials: {
            token: "1/abcdefABCDEFGHIJKLMNOPQRSTUVWXYZabcdefgh",
            expires_at: 1_773_128_240,
            expires: true
          },
          extra: {
            identifier_type: "1",
            method: "idcatmobil",
            assurance_level: "low",
            status: "ok"
          }
        }
      }
    end

    context "when omniauth_registration event is notified" do
      context "when authorization is created with success" do
        it "notifies the user for the success" do
          expect(Decidim::EventsManager)
            .to receive(:publish)
            .with(
              event: "decidim.verifications.idcat_mobil.ok",
              event_class: Decidim::IdcatMobil::VerificationSuccessNotification,
              resource: user,
              affected_users: [user],
              extra: {
                status: :ok,
                errors: []
              }
            )

          VerificationJob.new.perform(oauth_data)
        end
      end

      context "when authorization creation fails" do
        let(:oauth_data) do
          super().merge(status: "invalid", "status" => "invalid")
        end

        it "notifies the user for the failure" do
          expect(Decidim::EventsManager)
            .to receive(:publish)
            .with(hash_including(
                    event: "decidim.verifications.idcat_mobil.invalid",
                    event_class: Decidim::IdcatMobil::VerificationInvalidNotification,
                    resource: user,
                    affected_users: [user],
                    extra: hash_including(
                      status: :invalid,
                      errors: ["Unique cannot be blank"]
                    )
                  ))

          oauth_data.delete(:uid)
          VerificationJob.new.perform(oauth_data)
        end
      end
    end

    context "when the method is certificat" do
      before { oauth_data[:raw_data][:extra][:method] = "certificat" }

      it "grants the authorization and notifies the user" do
        expect(Decidim::EventsManager).to receive(:publish).with(hash_including(event: "decidim.verifications.idcat_mobil.ok"))

        VerificationJob.new.perform(oauth_data)

        expect(Decidim::Authorization.find_by(user:, name: "valid")).to be_granted
      end
    end

    context "when the method is not accepted" do
      before { oauth_data[:raw_data][:extra][:method] = "unknown" }

      it "does not grant the authorization and notifies the user" do
        expect(Decidim::EventsManager)
          .to receive(:publish)
          .with(hash_including(
                  event: "decidim.verifications.idcat_mobil.invalid",
                  extra: hash_including(errors: [I18n.t("decidim.verifications.valid.errors.invalid_method", accepted_methods: "idcatmobil, certificat")])
                ))

        VerificationJob.new.perform(oauth_data)

        expect(Decidim::Authorization.find_by(user:, name: "valid")).to be_nil
      end

      context "when called with notify_invalid: false (on login)" do
        it "does not notify the user" do
          expect(Decidim::EventsManager).not_to receive(:publish)

          VerificationJob.new.perform(oauth_data, notify_invalid: false)
        end
      end
    end

    context "when the method is accepted by configuration" do
      before do
        allow(Decidim::Valid).to receive(:accepted_methods).and_return(%w(certificat))
      end

      it "rejects the methods not configured" do
        VerificationJob.new.perform(oauth_data)

        expect(Decidim::Authorization.find_by(user:, name: "valid")).to be_nil
      end
    end

    context "when the user already has the authorization" do
      let!(:authorization) { create(:authorization, :granted, user:, name: "valid", unique_id: "00000000K", granted_at:) }

      context "and it has not expired" do
        let(:granted_at) { 1.day.ago }

        it "does nothing" do
          expect(Decidim::EventsManager).not_to receive(:publish)

          VerificationJob.new.perform(oauth_data)

          expect(authorization.reload.granted_at).to be_within(1.second).of(granted_at)
        end
      end

      context "and it has expired" do
        let(:granted_at) { 100.days.ago }

        it "renews it" do
          VerificationJob.new.perform(oauth_data, notify_invalid: false)

          expect(authorization.reload.granted_at).to be_within(1.minute).of(Time.current)
          expect(authorization).not_to be_expired
        end
      end
    end
  end
end
