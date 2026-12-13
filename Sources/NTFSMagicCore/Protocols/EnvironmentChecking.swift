import Foundation

public protocol EnvironmentChecking: Sendable {
    func checkDependencies(customNTFS3GPath: String) async -> DependencyStatus
}
