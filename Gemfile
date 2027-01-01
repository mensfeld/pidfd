# frozen_string_literal: true

source "https://rubygems.org"

# Specify your gem's dependencies in pidfd.gemspec
gemspec

group :development do
  gem "bundler"
  gem "rake"
end

group :test do
  gem "rspec"
  # Coverage runs only on Ruby 4.1, so SimpleCov may drop support for older versions we test on
  gem "simplecov", install_if: -> { RUBY_ENGINE == "ruby" && RUBY_VERSION.start_with?("4.1.") }
  gem "warning"
end
