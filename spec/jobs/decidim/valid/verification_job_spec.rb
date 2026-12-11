# frozen_string_literal: true

require "spec_helper"

module Decidim::Valid
  describe VerificationJob do
    let!(:organization) { create(:organization, host: "#{SecureRandom.hex(10)}.example.com") }
    let!(:user) { create(:user, organization:) }
    let!(:identity) { create(:identity, provider: "idcat_mobil", uid: "00000000K", user:) }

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
                      errors: array_including("Unique cannot be blank")
                    )
                  ))

          oauth_data.delete(:uid)
          VerificationJob.new.perform(oauth_data)
        end
      end

      it "grants certificate verification without confirming the user's email" do
        user.update!(confirmed_at: nil)
        oauth_data[:raw_data][:extra][:method] = "certificat"

        expect { described_class.perform_now(oauth_data) }
          .to change { Decidim::Authorization.where(user:, name: "valid").count }.by(1)
        expect(user.reload).not_to be_confirmed
      end

      it "renews an expired authorization from fresh evidence" do
        authorization = create(:authorization, user:, name: "valid", unique_id: identity.uid, granted_at: 1.year.ago)

        expect { described_class.perform_now(oauth_data) }.to(change { authorization.reload.granted_at })
        expect(authorization).not_to be_expired
      end

      it "does not renew an active matching grant or notify twice" do
        allow(Decidim::EventsManager).to receive(:publish)
        described_class.perform_now(oauth_data)
        authorization = Decidim::Authorization.find_by!(user:, name: "valid")

        expect { described_class.perform_now(oauth_data) }.not_to(change { authorization.reload.granted_at })
        expect(Decidim::EventsManager).to have_received(:publish).once
      end

      it "does not mistake another organization's authorization for this user's grant" do
        create(:authorization, name: "valid", unique_id: identity.uid)

        expect { described_class.perform_now(oauth_data) }
          .to change { Decidim::Authorization.where(user:, name: "valid").count }.by(1)
      end

      it "rejects missing evidence and an identity owned by another user" do
        oauth_data[:raw_data] = {}
        oauth_data[:identity_id] = create(:identity).id

        expect { described_class.perform_now(oauth_data) }
          .not_to(change { Decidim::Authorization.where(user:, name: "valid").count })
      end

      it "grants a previously ungranted authorization" do
        authorization = create(:authorization, user:, name: "valid", unique_id: identity.uid, granted_at: nil)

        described_class.perform_now(oauth_data)

        expect(authorization.reload).to be_granted
      end

      it "reports another account's authorization as a conflict rather than a successful no-op" do
        other_user = create(:user, organization:)
        other_authorization = create(:authorization, user: other_user, name: "valid", unique_id: identity.uid)
        allow(Decidim::EventsManager).to receive(:publish)

        described_class.perform_now(oauth_data)

        expect(Decidim::Authorization.where(user:, name: "valid")).to be_empty
        expect(other_authorization.reload.user).to eq(other_user)
        expect(Decidim::EventsManager).to have_received(:publish)
          .with(hash_including(event: "decidim.verifications.idcat_mobil.invalid"))
      end
    end
  end
end
