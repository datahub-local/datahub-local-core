# Creates the first Sure account and family once, then the bank accounts, the
# lake categories, and the finance sync's API key. Writes the runtime values the
# Airflow DAG reads into /out, where the kubectl sidecar applies them to the
# finance-sure Secret in the data namespace.
#
# Idempotent: the first-user block is guarded by User.exists?, accounts and
# categories are matched by name, and an active named API key is reused. Running
# it again only rewrites the same Secret.
require "json"

def out(name, content)
  File.write(File.join("/out", name), content)
end

accounts_config = JSON.parse(ENV.fetch("SURE_ACCOUNTS"))
categories = JSON.parse(ENV.fetch("SURE_CATEGORIES"))
account_map = {}
category_map = {}

ActiveRecord::Base.transaction do
  User.lock_first_user_role!
  next if User.exists?

  user = User.new(
    email: ENV.fetch("SURE_OWNER_EMAIL"),
    password: ENV.fetch("SURE_OWNER_PASSWORD")
  )
  user.family = Family.new
  user.role = User.role_for_new_family_creator
  user.save!

  puts "created the first Sure user with role=#{user.role}"
end

owner = User.order(:id).first!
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
  key: SecureRandom.hex(32)
)

out("base_url", ENV.fetch("SURE_BASE_URL"))
out("api_key", api_key.plain_key)
out("accounts.json", JSON.generate(account_map))
out("categories.json", JSON.generate(category_map))
out(".done", "")
