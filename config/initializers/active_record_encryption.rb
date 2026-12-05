encryption_config = Rails.application.config.active_record.encryption
credentials = Rails.application.credentials.active_record_encryption || {}
key_generator = Rails.application.key_generator

primary_key = ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"].presence ||
  credentials[:primary_key].presence ||
  encryption_config[:primary_key].presence ||
  key_generator.generate_key("active_record_encryption:primary_key", 32).unpack1("H*")

deterministic_key = ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"].presence ||
  credentials[:deterministic_key].presence ||
  encryption_config[:deterministic_key].presence ||
  key_generator.generate_key("active_record_encryption:deterministic_key", 32).unpack1("H*")

key_derivation_salt = ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"].presence ||
  credentials[:key_derivation_salt].presence ||
  encryption_config[:key_derivation_salt].presence ||
  key_generator.generate_key("active_record_encryption:key_derivation_salt", 32).unpack1("H*")

ActiveRecord::Encryption.configure(
  primary_key: primary_key,
  deterministic_key: deterministic_key,
  key_derivation_salt: key_derivation_salt
)
