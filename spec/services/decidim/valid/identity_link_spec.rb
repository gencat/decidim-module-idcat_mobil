# frozen_string_literal: true

require "spec_helper"

describe Decidim::Valid::IdentityLink do
  let(:user) { create(:user, :admin, :confirmed) }
  let(:organization) { user.organization }
  let(:raw_data) { { provider: "idcat_mobil", uid: "certificate-test-uid", extra: { method: "certificat", status: "ok" } } }
  let(:token) { described_class.issue!(user) }

  def approve
    described_class.approve!(token, organization)
  end

  it "requires explicit approval and consumes both mailbox and linking proofs once" do
    expect(described_class.mailbox_user(token, organization)).to eq(user)
    expect(described_class.mailbox_user(token, organization)).to eq(user)
    expect(user.identities).to be_empty
    pending = approve
    expect { approve }.to raise_error(Decidim::Valid::AuthenticationError, "restart")

    described_class.complete!(pending, raw_data, organization)
    expect(user.identities.find_by!(provider: "idcat_mobil").uid).to eq(raw_data[:uid])
    expect { described_class.complete!(pending, raw_data, organization) }
      .to raise_error(Decidim::Valid::AuthenticationError, "restart")
  end

  it "rejects tokens for another organization or purpose and expires them at 30 minutes" do
    expect(described_class.mailbox_user(token, create(:organization))).to be_nil
    wrong_purpose = Rails.application.message_verifier(described_class::DATA_KEY)
                         .generate({ "user_id" => user.id }, purpose: "password_reset", expires_in: 30.minutes)
    expect(described_class.mailbox_user(wrong_purpose, organization)).to be_nil
    issued_at = user.reload.extended_data.dig(described_class::DATA_KEY, "issued_at")

    travel_to(Time.zone.at(issued_at) + 30.minutes) do
      expect(described_class.mailbox_user(token, organization)).to be_nil
    end
  end

  it "invalidates mailbox approval when the stored email changes" do
    token
    user.skip_reconfirmation!
    user.update!(email: "new@example.org")
    expect(described_class.mailbox_user(token, organization)).to be_nil
  end

  it "rejects expired, cross-account, cross-organization and forged approvals" do
    pending = approve
    [
      pending.merge("approved_at" => 30.minutes.ago.to_i),
      pending.merge("user_id" => create(:user, :admin, organization:).id),
      pending.merge("organization_id" => create(:organization).id),
      pending.merge("approval" => "forged")
    ].each do |invalid|
      expect { described_class.complete!(invalid, raw_data, organization) }
        .to raise_error(Decidim::Valid::AuthenticationError, "restart")
    end
    expect(user.identities).to be_empty
  end

  it "rechecks account eligibility and email after approval" do
    pending = approve
    user.update!(admin: false)
    expect { described_class.complete!(pending, raw_data, organization) }
      .to raise_error(Decidim::Valid::AuthenticationError, "restart")
    user.update!(admin: true, blocked: true)
    expect { described_class.complete!(pending, raw_data, organization) }
      .to raise_error(Decidim::Valid::AuthenticationError, "restart")
    user.skip_reconfirmation!
    user.update!(blocked: false, email: "changed@example.org")
    expect { described_class.complete!(pending, raw_data, organization) }
      .to raise_error(Decidim::Valid::AuthenticationError, "restart")
    expect(user.identities).to be_empty
  end

  it "never replaces an identity or consumes approval on a UID conflict" do
    pending = approve
    other_identity = create(:identity, organization:, user: create(:user, organization:), provider: "idcat_mobil", uid: raw_data[:uid])

    expect { described_class.complete!(pending, raw_data, organization) }
      .to raise_error(Decidim::Valid::AuthenticationError, "identity_conflict")
    expect(other_identity.reload.user).not_to eq(user)
    expect(user.reload.extended_data[described_class::DATA_KEY]).to be_present
    expect(user.identities).to be_empty
  end

  it "does not replace this account's existing VÀLid identity" do
    pending = approve
    identity = create(:identity, user:, provider: "idcat_mobil", uid: "previous-uid")

    expect { described_class.complete!(pending, raw_data, organization) }
      .to raise_error(Decidim::Valid::AuthenticationError, "identity_conflict")
    expect(identity.reload.uid).to eq("previous-uid")
  end

  it "does not accept mobile authentication for explicit linking when the login flag is disabled" do
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(false)
    pending = approve
    raw_data[:extra][:method] = "idcatmobil"

    expect { described_class.complete!(pending, raw_data, organization) }
      .to raise_error(Decidim::Valid::AuthenticationError, "restart")
    expect(user.identities).to be_empty
  end

  it "throttles sends and does not issue proofs for linked, non-admin or invited accounts" do
    expect(token).to be_present
    expect(described_class.issue!(user)).to be_nil
    expect(described_class.issue!(create(:user, :confirmed))).to be_nil
    invited = create(:user, :admin, invitation_token: "invitation", invitation_created_at: Time.current)
    expect(described_class.issue!(invited)).to be_nil
    linked = create(:user, :admin, :confirmed)
    create(:identity, user: linked, provider: "idcat_mobil")
    expect(described_class.issue!(linked)).to be_nil
  end
end
