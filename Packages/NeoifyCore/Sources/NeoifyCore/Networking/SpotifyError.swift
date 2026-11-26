import Foundation

public enum SpotifyError: Error, Sendable, Equatable, LocalizedError {
    case missingClientID
    case invalidClientID
    case unauthenticated
    case invalidCallback(String)
    case oauthDenied(String)
    case tokenRefreshFailed(String)
    case noActiveDevice
    case premiumRequired
    case rateLimited(retryAfterSeconds: TimeInterval, reason: String?)
    case forbidden(message: String?)
    case apiError(statusCode: Int, message: String?, reason: String?)
    case decodingFailed(String)
    case transportError(String)

    public var errorDescription: String? {
        switch self {
        case .missingClientID:
            return "未配置 Spotify Client ID，请先在引导页或设置中填写。"
        case .invalidClientID:
            return "Spotify Client ID 格式无效，请检查是否包含多余空格或非法字符。"
        case .unauthenticated:
            return "当前未登录 Spotify，请重新授权。"
        case .invalidCallback(let detail):
            return "授权回调无效：\(detail)"
        case .oauthDenied(let reason):
            return "Spotify 授权已取消或被拒绝（\(reason)）。"
        case .tokenRefreshFailed(let detail):
            return "刷新访问令牌失败，请重新登录（\(detail)）。"
        case .noActiveDevice:
            return "未检测到活跃的 Spotify Connect 播放设备，请先在手机或电脑上打开 Spotify。"
        case .premiumRequired:
            return "此远程控制功能需要有效的 Spotify Premium 订阅。"
        case .rateLimited(let retryAfter, let reason):
            let seconds = Int(ceil(retryAfter))
            if let reason, !reason.isEmpty {
                return "Spotify API 触发配额限制（\(reason)），将在 \(seconds) 秒后自动恢复同步。"
            }
            return "Spotify API 请求过于频繁，将在 \(seconds) 秒后自动恢复同步。"
        case .forbidden(let message):
            return message ?? "Spotify 拒绝了当前操作，请检查开发者白名单或授权权限。"
        case .apiError(let statusCode, let message, let reason):
            let parts = [message, reason].compactMap { $0 }.filter { !$0.isEmpty }
            if parts.isEmpty {
                return "Spotify API 返回错误（HTTP \(statusCode)）。"
            }
            return "Spotify API 错误（HTTP \(statusCode)）：\(parts.joined(separator: " / "))"
        case .decodingFailed(let detail):
            return "解析 Spotify 响应失败：\(detail)"
        case .transportError(let detail):
            return "网络请求失败：\(detail)"
        }
    }
}
