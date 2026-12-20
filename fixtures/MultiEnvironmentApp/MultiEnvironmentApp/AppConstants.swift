//
//  AppConstants.swift
//  MultiEnvironmentApp
//
//  Centralises access to secrets, so the rest of the app never names them
//  directly. key(for:) comes from the generated SecureKeys.swift; there is
//  nothing to import.
//
//  Usage:
//      let url = AppConstants.apiBaseURL
//

import Foundation

enum AppConstants {

    // MARK: - API

    /// Base URL built from the environment-specific API key.
    /// Replace the placeholder host with your real backend URL.
    static var apiBaseURL: URL {
        URL(string: "https://api.example.com")!
    }

    /// Raw API key — use only in secure network requests, never log it.
    static var apiKey: String {
        key(for: \.apiKey)
    }

    // MARK: - Analytics

    /// Analytics write key — passed to your analytics SDK initializer.
    static var analyticsKey: String {
        key(for: \.analyticsKey)
    }

    // MARK: - Development only

    // debugToken exists only in development, and featureFlagKey in development and
    // staging. Debug builds use development (see the README), so these compile there;
    // a Release build (production) has neither, so code reading them must stay in #if DEBUG.
    #if DEBUG
    /// Debug token, development only
    static var debugToken: String {
        key(for: \.debugToken)
    }

    /// Feature-flag service key, development and staging
    static var featureFlagKey: String {
        key(for: \.featureFlagKey)
    }
    #endif
}
