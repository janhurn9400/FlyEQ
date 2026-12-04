import Foundation
import RaceKit
import SwiftUI
import UniformTypeIdentifiers

/// The diagnostic report as a file for `.fileExporter` (JSON, read-only data from the buds and the log).
struct DiagnosticsDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data
    let fileName: String

    init(data: Data, fileName: String) {
        self.data = data
        self.fileName = fileName
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        fileName = configuration.file.filename ?? "FlyEQ-Diagnose.json"
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

extension JSONDecoder {
    static let iso: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

/// "Diagnose exportieren": reads (only reads) chip, settings and a few memory areas, then offers the file.
struct DiagnosticsExportRow: View {
    @Environment(AppModel.self) private var model
    @State private var document: DiagnosticsDocument?
    @State private var exporting = false
    @State private var reading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Diagnose")
                Spacer()
                Button(reading ? String(localized: "Wird gelesen …") : String(localized: "Exportieren …")) {
                    reading = true
                    Task {
                        document = await model.makeDiagnostics()
                        reading = false
                        exporting = document != nil
                    }
                }
                .disabled(!model.isReady || reading)
            }
            Text("Liest Chip, Firmware, Einstellungen und einige Speicherbereiche der Earbuds aus (nur lesen) und speichert sie mit dem Log als Datei. Enthält den Gerätenamen. Hilft, weitere Earbuds freizuschalten.")
                .font(.app(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: document?.fileName) { _ in }
    }
}
