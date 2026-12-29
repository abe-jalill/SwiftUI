import Foundation
import CoreNFC

/// Core NFC callbacks and requests are serialized on DispatchQueue.main.
final class NFCKeyReader: NSObject, NFCNDEFReaderSessionDelegate {
    private enum Operation { case read, write(TagKey) }
    private var operation: Operation = .read
    private var session: NFCNDEFReaderSession?
    private var continuation: CheckedContinuation<TagKey, Error>?

    func read() async throws -> TagKey {
        #if LATCH_UI_PREVIEW && targetEnvironment(simulator)
        try await Task.sleep(nanoseconds: 250_000_000)
        return UIPreviewSupport.scannedKey
        #else
        return try await begin(.read)
        #endif
    }

    func write(_ key: TagKey) async throws {
        #if LATCH_UI_PREVIEW && targetEnvironment(simulator)
        try await Task.sleep(nanoseconds: 250_000_000)
        UIPreviewSupport.scannedKey = key
        #else
        _ = try await begin(.write(key))
        #endif
    }

    func cancel() {
        finish(.failure(LatchError.message("Scanning was cancelled.")))
    }

    private func begin(_ operation: Operation) async throws -> TagKey {
        guard NFCNDEFReaderSession.readingAvailable else {
            throw LatchError.message("NFC needs a supported real iPhone. It isn't available in the Simulator.")
        }
        guard continuation == nil else { throw LatchError.message("A key scan is already in progress.") }
        self.operation = operation
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let session = NFCNDEFReaderSession(delegate: self, queue: .main, invalidateAfterFirstRead: false)
            session.alertMessage = {
                switch operation {
                case .read: return "Hold the top of your iPhone near your Latch key."
                case .write: return "Hold the top of your iPhone near a blank tag. Keep it still until pairing finishes."
                }
            }()
            self.session = session
            session.begin()
        }
    }

    func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        guard session === self.session else { return }
        self.session = nil
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume(throwing: LatchError.message("The scan ended. Try again when you're ready."))
    }

    func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {}

    func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [NFCNDEFTag]) {
        guard session === self.session else { return }
        guard tags.count == 1, let tag = tags.first else {
            session.alertMessage = "Move other tags away and scan just one key."
            session.restartPolling()
            return
        }
        session.connect(to: tag) { [weak self] error in
            guard let self = self, session === self.session else { return }
            if let error = error { self.finish(.failure(error)); return }
            tag.readNDEF { [weak self] message, error in
                guard let self = self, session === self.session else { return }
                if let error = error {
                    // Core NFC explicitly reports a zero-length NDEF message for some blank tags.
                    // Connection failures and corrupt messages are never treated as permission to overwrite.
                    if case .write(let key) = self.operation,
                       let error = error as? NFCReaderError, error.code == .ndefReaderSessionErrorZeroLengthMessage {
                        self.write(key, to: tag, in: session)
                    } else { self.finish(.failure(error)) }
                    return
                }
                switch self.operation {
                case .read:
                    guard let record = message?.records.first(where: {
                        $0.typeNameFormat == .media && $0.type == Data(TagKey.mimeType.utf8)
                    }) else {
                        self.finish(.failure(LatchError.message("This isn't a Latch key. Scan a paired tag.")))
                        return
                    }
                    do { self.finish(.success(try TagKey(encoded: record.payload))) }
                    catch { self.finish(.failure(error)) }
                case .write(let key):
                    if let existing = message?.records.first,
                       message?.records.count == 1, existing.typeNameFormat == .media,
                       existing.type == Data(TagKey.mimeType.utf8), existing.payload == key.encoded {
                        // Retry after a verified write but failed local commit. No overwrite occurs.
                        self.finish(.success(key))
                        return
                    }
                    let isEmpty = message?.records.allSatisfy {
                        $0.typeNameFormat == .empty && $0.type.isEmpty && $0.identifier.isEmpty && $0.payload.isEmpty
                    } ?? true
                    guard isEmpty else {
                        self.finish(.failure(LatchError.message("This tag already contains data. Use a blank tag; Latch won't overwrite it.")))
                        return
                    }
                    self.write(key, to: tag, in: session)
                }
            }
        }
    }

    private func write(_ key: TagKey, to tag: NFCNDEFTag, in session: NFCNDEFReaderSession) {
        tag.queryNDEFStatus { [weak self] status, capacity, error in
            guard let self = self, session === self.session else { return }
            if let error = error { self.finish(.failure(error)); return }
            let record = NFCNDEFPayload(format: .media, type: Data(TagKey.mimeType.utf8), identifier: Data(), payload: key.encoded)
            let message = NFCNDEFMessage(records: [record])
            guard status == .readWrite, capacity >= message.length else {
                self.finish(.failure(LatchError.message("Use a writable NFC tag with enough free memory, such as a blank NTAG213.")))
                return
            }
            tag.writeNDEF(message) { [weak self] error in
                guard let self = self, session === self.session else { return }
                if let error = error { self.finish(.failure(error)); return }
                tag.readNDEF { [weak self] verified, error in
                    guard let self = self, session === self.session else { return }
                    guard error == nil, let value = verified?.records.first,
                          value.typeNameFormat == .media, value.type == Data(TagKey.mimeType.utf8), value.payload == key.encoded else {
                        self.finish(.failure(LatchError.message("Couldn't verify the written key. Don't use this tag until it has been checked.")))
                        return
                    }
                    session.alertMessage = "Your physical key is ready."
                    self.finish(.success(key))
                }
            }
        }
    }

    private func finish(_ result: Result<TagKey, Error>) {
        let session = self.session
        let continuation = self.continuation
        self.session = nil
        self.continuation = nil
        switch result {
        case .success: session?.invalidate()
        case .failure: session?.invalidate(errorMessage: "Couldn't complete the key scan. Please try again.")
        }
        continuation?.resume(with: result)
    }
}
