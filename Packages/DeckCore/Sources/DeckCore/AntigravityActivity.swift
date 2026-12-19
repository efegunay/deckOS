import Foundation

/// Antigravity sessions, tokens per minute and today's totals from Antigravity hooks (security.md
/// 5.21): the same tracker as Codex, with Antigravity's events (`AntigravityAgent`).
public typealias AntigravityActivity = AgentActivity<AntigravityAgent>
/// The Antigravity page's data at one moment (`DashboardState.antigravityActivity`).
public typealias AntigravityActivitySnapshot = CodexActivitySnapshot
