# Creates the first Sure owner, links it to the Dex identity, then the bank
# accounts, the lake categories, and the finance sync's API key. Writes the
# runtime values the Airflow DAG reads into /out, where the kubectl sidecar
# applies them to the finance-sure Secret in the data namespace.
#
# The owner has no local password: Sure authenticates it through Dex only. The
# identity row is created here so the first SSO login needs no link form, which
# would demand a password.
#
# Idempotent: the owner is created once, accounts and categories are matched by
# name, and an active named API key is reused. Running it again only rewrites the
# same Secret.
require "json"

def out(name, content)
  File.write(File.join("/out", name), content)
end

# Dex encodes the ID-token subject as base64url(proto3{user_id, conn_id})
# (server/tokens.GenSubject); Sure stores that string as the identity uid and
# matches SSO logins on it exactly.
def dex_subject(user_id, connector)
  body = [ 0x0a, user_id.bytesize ].pack("C2") + user_id +
         [ 0x12, connector.bytesize ].pack("C2") + connector
  [ body ].pack("m0").delete("=").tr("+/", "-_")
end

accounts_config = JSON.parse(ENV.fetch("SURE_ACCOUNTS"))
categories = JSON.parse(ENV.fetch("SURE_CATEGORIES"))
account_map = {}
category_map = {}

owner = ActiveRecord::Base.transaction do
  User.lock_first_user_role!
  if User.exists?
    User.order(:id).first!
  else
    user = User.new(
      email: ENV.fetch("SURE_OWNER_EMAIL"),
      skip_password_validation: true
    )
    user.family = Family.new
    user.role = User.role_for_new_family_creator
    user.save!

    puts "created the first Sure user with role=#{user.role} and no local password"
    user
  end
end

if owner.password_digest.present?
  # An earlier bootstrap created this owner with a local password. The account is
  # SSO-only, so the digest goes; the Dex identity below is the only credential.
  owner.update_columns(password_digest: nil)
  puts "cleared the owner's local password"
end

identity = owner.oidc_identities.find_or_initialize_by(
  provider: "openid_connect",
  uid: dex_subject(
    ENV.fetch("SURE_OWNER_DEX_USER_ID"),
    ENV.fetch("SURE_OWNER_DEX_CONNECTOR")
  )
)
identity.issuer = ENV.fetch("OIDC_ISSUER")
identity.info = { email: owner.email } if identity.new_record?
identity.save!

family = owner.family

accounts_config.each do |alias_name, config|
  name = config.fetch("name")
  account = family.accounts.find_by(name: name)
  unless account
    account = family.accounts.create_and_sync(
      {
        name: name,
        currency: config.fetch("currency", family.currency),
        balance: 0,
        accountable_type: config.fetch("type", "Depository"),
        owner: owner
      },
      opening_balance_date: Date.today - 2.years
    )
  end
  account_map[alias_name] = account.id
end

categories.each_with_index do |name, index|
  category = family.categories.find_or_create_by!(name: name) do |record|
    record.color = Category::COLORS[index % Category::COLORS.size]
    record.lucide_icon = Category.suggested_icon(name)
  end
  category_map[name] = category.id
end

api_key = owner.api_keys.active.visible.find_by(name: "finance-sync")
api_key ||= owner.api_keys.create!(
  name: "finance-sync",
  scopes: [ "read_write" ],
  source: "web",
  key: ApiKey.generate_secure_key
)

out("base_url", ENV.fetch("SURE_BASE_URL"))
out("api_key", api_key.plain_key)
out("accounts.json", JSON.generate(account_map))
out("categories.json", JSON.generate(category_map))
out(".done", "")
