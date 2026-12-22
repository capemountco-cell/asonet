import Foundation

/// Public configuration. The Supabase publishable key is designed to ship in
/// clients; every privileged operation runs inside the `aso-sync` edge function
/// with the service-role key, which never leaves the server.
enum Config {
    static let syncEndpoint = URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/aso-sync")!
    static let chartsEndpoint = URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/aso-charts")!
    /// Keyword ranks (SerpApi / SearchApi) and Google Trends. The API keys live in Supabase secrets.
    static let keywordsEndpoint = URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/aso-keywords")!
    /// App Store listing history (icon, name, screenshots, description, version).
    static let metaEndpoint = URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/aso-meta")!
    /// App Store keyword volumes, rankings and competitors from DataForSEO (US). The login stays in Supabase Vault.
    static let seoEndpoint = URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/aso-seo")!
    static let supabasePublishableKey = "sb_publishable_2DraoIRP7pOVEWa6syJeFQ_iA6qyw5M"
    /// Keyword scores are recomputed when older than this.
    static let rescoreAfter: TimeInterval = 7 * 24 * 3600
    static let maxKeywordsPerApp = 100
}
