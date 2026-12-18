#!/usr/bin/env ruby

module SecureKeys
  VERSION = '3.1.0'.freeze
  SUMMARY = 'Encrypts secrets into Apple apps at build time, without keeping them in git'.freeze
  DESCRIPTION = 'A CLI that reads secrets from the macOS Keychain or CI environment variables, encrypts each one with its own AES-256-GCM key and generates a git-ignored Swift file from an Xcode build phase. Also scans and lints source code for leaked credentials.'.freeze
  HOMEPAGE_URI = 'https://github.com/derian-cordoba/secure-keys'.freeze
  GEM_HOMEPAGE_URI = 'https://rubygems.pkg.github.com'.freeze
end
