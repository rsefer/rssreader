import Foundation
import CloudKit
import CryptoKit
import os

/// Syncs the skipped-item labels through the app's private CloudKit database.
///
/// Data model
/// ----------
/// - Container:  iCloud.com.seferdesign.rssreader  (private database only)
/// - Zone:       ReadStateZone
/// - Record:     SkippedItems-<hash of the account> (field `itemIDs`, [String])
@MainActor
final class CloudKitSyncService {

    static let containerIdentifier = "iCloud.com.seferdesign.rssreader"

    private static let zoneName = "ReadStateZone"
    private static let skippedRecordType = "SkippedItems"
    private static let skippedIDsField = "itemIDs"

    private let privateDB: CKDatabase
    private let zoneID: CKRecordZone.ID

    private var zoneReady = false

    init() {
        let container = CKContainer(identifier: Self.containerIdentifier)
        privateDB = container.privateCloudDatabase
        zoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
    }

    /// Merges local skipped IDs on first sync, then applies queued item-level changes.
    /// Returns nil when CloudKit is unavailable so local state and pending changes remain intact.
    func synchronizeSkippedItems(
        account: String,
        localIDs: Set<String>,
        changes: [String: Bool],
        isInitialSync: Bool
    ) async -> Set<String>? {
        do {
            try await ensureZoneReady()

            let recordID = CKRecord.ID(
                recordName: Self.skippedRecordName(for: account),
                zoneID: zoneID
            )

            for attempt in 0..<3 {
                let record = try await fetchSkippedRecord(with: recordID)
                let remoteIDs = Set(record[Self.skippedIDsField] as? [String] ?? [])
                let ids = SkippedItems.synchronizedIDs(
                    remoteIDs: remoteIDs,
                    localIDs: localIDs,
                    pendingChanges: changes,
                    isInitialSync: isInitialSync
                )

                let changed =
                    record[Self.skippedIDsField] == nil
                    || remoteIDs != ids
                guard changed else { return ids }

                record[Self.skippedIDsField] = ids.sorted()
                do {
                    _ = try await privateDB.save(record)
                    return ids
                } catch let error as CKError where error.code == .serverRecordChanged && attempt < 2 {
                    continue
                }
            }
            return nil
        } catch {
            Log.sync.error("Could not sync skipped articles: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - Helpers

    private func ensureZoneReady() async throws {
        guard !zoneReady else { return }
        let zone = CKRecordZone(zoneID: zoneID)
        _ = try await privateDB.save(zone)
        zoneReady = true
    }

    private func fetchSkippedRecord(with recordID: CKRecord.ID) async throws -> CKRecord {
        do {
            return try await privateDB.record(for: recordID)
        } catch let error as CKError where error.code == .unknownItem {
            return CKRecord(recordType: Self.skippedRecordType, recordID: recordID)
        }
    }

    private static func skippedRecordName(for account: String) -> String {
        let digest = SHA256.hash(data: Data(account.utf8))
        let suffix = digest.map { String(format: "%02x", $0) }.joined()
        return "SkippedItems-\(suffix)"
    }
}
