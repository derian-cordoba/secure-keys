# frozen_string_literal: true

source 'https://rubygems.org'

ruby file: '.ruby-version'

gemspec path: '.'

# Add development dependencies
group :development do
  gem 'bump'
  gem 'rspec'
  gem 'rubocop'
  gem 'simplecov'
end

# The IDE debugger. Its native extension doesn't build on Ruby 4.0, so script/test-docker skips it
group :debug do
  gem 'ruby-debug-ide'
end
