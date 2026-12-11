# Decidim::IdcatMobil

User registration and login through IdCat Mòbil, an authentication method that uses OAuth 2.0 protocol.
_IdCat mòbil_ is an identity validator from VÀLid (Validador d'Identitats del Consorci AOC).

User is also verified with a VÀLid authorization.

## Installation

Add this line to your application's Gemfile:

```ruby
gem 'decidim-idcat_mobil'
```

And then execute:

```bash
bundle install
```

Verifications by default will expire after 90 days but optionally you can set it to your needs by setting the `VERIFICATION_EXPIRATION_TIME` environment variable.

```bash
# change default value from 90 days to a whole year
VERIFICATION_EXPIRATION_TIME=365
```

## Usage

To use it you have to first configure the omniauth-idcat_mobil.

### omniauth-idcat_mobil configuration
`IdCat mòbil` will be available as a configurable OAuth2 strategy.
Check how social providers work in [Decidim's related documentation](https://docs.decidim.org/en/develop/services/social_providers).

Since Decidim 0.31, OmniAuth providers are no longer configured in `config/secrets.yml`. This module registers the `idcat_mobil` provider in `Decidim.omniauth_providers` automatically, so you only have to set these environment variables:

```bash
IDCAT_MOBIL_CLIENT_ID=your-client-id
IDCAT_MOBIL_CLIENT_SECRET=your-client-secret
IDCAT_MOBIL_SITE_URL=https://your-valid-site-url
```

The provider is enabled when `IDCAT_MOBIL_CLIENT_ID` is present. The credentials can also be set (or overridden) per organization from the system panel (`/system`).

If you need a custom configuration, define the provider in your app's `config/initializers/decidim.rb`. The module will not overwrite it:

```ruby
Decidim.configure do |config|
  config.omniauth_providers[:idcat_mobil] = {
    enabled: true,
    client_id: ENV.fetch("IDCAT_MOBIL_CLIENT_ID", nil),
    client_secret: ENV.fetch("IDCAT_MOBIL_CLIENT_SECRET", nil),
    site_url: ENV.fetch("IDCAT_MOBIL_SITE_URL", nil),
    icon_path: "media/images/idcat_mobil-icon.svg"
  }
end
```

Note: if your app replaces the whole hash (`config.omniauth_providers = { ... }`), you must include the `idcat_mobil` key there too, or the provider will be removed.


Refer to `omniauth-idcat_mobil` gem for further documentation.

### Certificate verification and administrator login

The OmniAuth provider remains `idcat_mobil` for both supported AOC authentication
methods: `idcatmobil` and `certificat`. Successful verification requires an actual
`ok` status and an identity matching the user and organization.

The module retains minimal trusted callback evidence in the existing Rails
session for 30 minutes while the user completes their profile. It does not retain
OAuth credentials in that evidence, queued verification payloads, or new
authorization metadata. Missing or expired evidence requires a new VÀLid
authentication.

Certificate registrations without an email from AOC must supply a real email and
confirm it before accessing the account, even if the host permits some
unconfirmed access. The existing idCAT Mòbil email/confirmation flow is preserved.
Decidim/Devise sends the confirmation instructions to the entered address; mail
delivery requires working application mail settings and queue processing.
Granting `valid` does not confirm the email. Verification notification policy and
delivery are unchanged.

Registration and subsequent VÀLid login both trigger verification. A fresh
successful authentication can grant a missing authorization or renew an expired
one. An active matching authorization is not renewed on every login.
Grants use the registered workflow name `valid`. Historical records are not
rewritten; the next successful VÀLid login can grant a missing `valid`
authorization even if an old record used the handler class name instead.

Organization administrators (`admin: true`) require a certificate-authenticated
session by default. Configure this **login-only** requirement with:

```bash
VALID_ADMIN_CERTIFICATE_LOGIN_REQUIRED=true
# Restore the previous administrator login methods:
# VALID_ADMIN_CERTIFICATE_LOGIN_REQUIRED=false
```

Only the literal values `true` and `false` are accepted. Set the environment
variable before starting the application, or set
`Decidim::Valid.admin_certificate_login_required` in an application initializer.
The flag does not disable general VÀLid verification, registration, email
confirmation, or login verification retries. It does not apply to `/system`
administrators or non-admin management roles.

With the requirement enabled, passwords, other providers, remember-me, and an old
`valid` authorization cannot substitute for certificate authentication.
Existing non-certificate administrator sessions and users promoted during such
a session must reauthenticate. Prepare existing administrator identities and
certificate access before enabling this in a deployment.

### First certificate linking for existing administrators

An existing matching `idcat_mobil` identity needs no relinking, including one
previously used with idCAT Mòbil. If an invited/promoted administrator has no
matching identity:

1. Accept the normal invitation, or request instructions at
   `/valid/identity_link/new` using the account's existing email. Requests return
   the same public response whether or not an eligible account exists.
2. Open the email and explicitly continue. A GET from an email scanner does not
   consume the token or open an administrator session.
3. Authenticate with a certificate through the displayed VÀLid button. The
   callback must belong to that browser's new OAuth transaction.
4. The module atomically attaches the AOC UID through `Decidim::Identity` and
   consumes the one-use approval, then applies normal account/login checks.

With mandatory certificate login enabled, accepted administrator invitations
continue into linking instead of automatically signing in. The dedicated email
link expires after 30 minutes; an approved linking transaction also lasts 30
minutes. Only token/approval digests, email binding and timestamps are retained
temporarily in the existing user's `extended_data`. No new tables are needed.
Requests are limited to one email per account per minute and five requests per
IP per minute.

The flow rechecks account eligibility and identity ownership. It cannot replace
an existing VÀLid identity, merge accounts or assign administrator roles.
Disabling mandatory certificate login does not weaken these linking safeguards.
Typing an email, mailbox proof alone, or certificate proof alone cannot link an
administrator account. An unexpected provider email on a first certificate
callback does not bypass this explicit linking flow.

The enrollment policy proves mailbox control plus possession of a supported
certificate, not a match to a preapproved personal UID. Certificate replacement
and lost-mailbox recovery require an operator procedure outside this module.

## Contributing

See [Decidim](https://github.com/decidim/decidim).

### Run tests

Create a dummy app in your application (if not present):

```bash
bundle exec rake decidim:generate_external_test_app
```

And run tests:

```bash
bundle exec rspec spec/
```

## License


The Department d'Exteriors of [Generalitat de Catalunya](http://gencat.cat) makes this gem available as open source under the terms of the GNU AFFERO GENERAL PUBLIC LICENSE.

Authored by [CodiTramuntana](http://coditramuntana.com).
