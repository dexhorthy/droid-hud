import Foundation

public struct DiskUsage: Codable, Hashable, Sendable {
    public var availBytes: Double
    public var totalBytes: Double
    public var band: String?
    public init(availBytes: Double, totalBytes: Double, band: String? = nil) { self.availBytes = availBytes; self.totalBytes = totalBytes; self.band = band }
    public var usedFraction: Double { totalBytes > 0 ? 1 - availBytes / totalBytes : 0 }
}

public struct ComputerResources: Codable, Hashable, Sendable {
    public var cpuMillis: Double?
    public var memoryMiB: Double?
    public var diskGiB: Double?
}

public struct Computer: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var providerType: String?
    public var status: String?
    public var providerStatus: String?
    public var lastSeenAt: Double?
    public var createdAt: Double?
    public var disk: DiskUsage?
    public var effectiveResources: ComputerResources?
    public var remoteUser: String?
    public var hostId: String?
    public var ownerPrincipalKind: String?
    public var viewerCanRestart: Bool?
    public var clonedRepoDirectories: [String]?

    public init(id: String, name: String, providerType: String? = nil, status: String? = nil,
                providerStatus: String? = nil, lastSeenAt: Double? = nil, disk: DiskUsage? = nil) {
        self.id = id; self.name = name; self.providerType = providerType; self.status = status
        self.providerStatus = providerStatus; self.lastSeenAt = lastSeenAt; self.disk = disk
    }

    public var isHealthy: Bool { status != "error" && providerStatus != "failed" }

    /// Considered online when it reported in during the last five minutes, or when
    /// the provider says it is running and there is no heartbeat to go on.
    public func isOnline(now: Date = Date()) -> Bool {
        if let seen = lastSeenAt { return now.timeIntervalSince1970 * 1000 - seen < 5 * 60 * 1000 }
        return providerStatus == "running" || status == "active"
    }
}

public struct ComputerList: Codable, Sendable {
    public var computers: [Computer]
}

public struct ComputerMetricSample: Codable, Hashable, Sendable {
    public var timestamp: String
    public var cpuUsedPct: Double
    public var cpuCount: Double
    public var memUsed: Double
    public var memTotal: Double
    public var diskUsed: Double
    public var diskTotal: Double

    public init(timestamp: String, cpuUsedPct: Double, cpuCount: Double, memUsed: Double, memTotal: Double, diskUsed: Double, diskTotal: Double) {
        self.timestamp = timestamp; self.cpuUsedPct = cpuUsedPct; self.cpuCount = cpuCount
        self.memUsed = memUsed; self.memTotal = memTotal; self.diskUsed = diskUsed; self.diskTotal = diskTotal
    }
}

public struct Whoami: Codable, Hashable, Sendable {
    public var userId: String
    public var orgId: String?
    /// `human` or `service`. Older responses omit it.
    public var principalKind: String?
    public var region: String?
    public init(userId: String, orgId: String?, principalKind: String? = nil) {
        self.userId = userId; self.orgId = orgId; self.principalKind = principalKind
    }
    public var isServiceAccount: Bool { principalKind.map { $0 == "service" } ?? userId.hasPrefix("sa_") }
}

public struct HealthStatus: Codable, Hashable, Sendable {
    public var status: String
    public var timestamp: String?
    public var region: String?
    public var deploySha: String?
    public init(status: String, timestamp: String? = nil, region: String? = nil, deploySha: String? = nil) {
        self.status = status; self.timestamp = timestamp; self.region = region; self.deploySha = deploySha
    }
    public var isOK: Bool { status.lowercased() == "ok" }
}

public struct BillingLimits: Codable, Hashable, Sendable {
    public var usesTokenRateLimitsBilling: Bool?
    public var hasActiveSubscription: Bool?
    public var overagePreference: String?
    /// Usage against the plan's rolling windows; only present on token-rate-limit billing.
    public var limits: UsageLimits?
    public var canManageOverage: Bool?
    public var extraUsageBalanceCents: Int?
    public var extraUsageAllowed: Bool?
    public init(usesTokenRateLimitsBilling: Bool? = nil, hasActiveSubscription: Bool? = nil, overagePreference: String? = nil,
                limits: UsageLimits? = nil) {
        self.usesTokenRateLimitsBilling = usesTokenRateLimitsBilling; self.hasActiveSubscription = hasActiveSubscription
        self.overagePreference = overagePreference; self.limits = limits
    }
}
