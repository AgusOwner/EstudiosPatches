import Foundation

/// Carpeta de entrega de parches: todo archivo .3106/.3105 que el usuario deje
/// en `Documents/Patches` (visible desde la app Archivos, AirDrop, etc.) se
/// instala solo en la biblioteca de Functions 3.0, sin pasar por el botón "Importar".
///
/// - Usa el mismo lector/instalador que el importador manual
///   (`PatchPackageCodec` + `PatchProjectLibrary.installImportedPackage`), así que
///   acepta exactamente los mismos paquetes.
/// - Es idempotente: recuerda (nombre#tamaño) lo ya procesado, por namespace, y
///   no reinstala algo que el usuario borró a propósito. Si el archivo cambia de
///   tamaño, se trata como una versión nueva.
/// - Los paquetes con contraseña sin llave guardada se dejan intactos (no se
///   pueden abrir sin que el usuario escriba la contraseña): se importan a mano.
/// - Los archivos inválidos no se tocan ni se borran.
enum PatchDropFolder {
    static let folderName = "Patches"
    private static let packageExtensions: Set<String> = ["3106", "3105"]

    private static func markerKey(for namespace: PatchLibraryNamespace) -> String {
        switch namespace {
        case .primary: return "argent.patchdrop.processed_v1"
        case .fast: return "argent.patchdrop.processed_v1.fast"
        case .drop: return "argent.patchdrop.processed_v1.drop"
        }
    }

    /// Carpeta `Documents/Patches` (se crea si no existe, para que el usuario la
    /// encuentre ya lista en Archivos).
    static func folderURL(fileManager: FileManager = .default) -> URL? {
        guard let documents = try? fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }
        let folder = documents.appendingPathComponent(folderName, isDirectory: true)
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        return folder
    }

    /// Devuelve cuántos paquetes se instalaron en esta pasada.
    @discardableResult
    static func importPending(namespace: PatchLibraryNamespace = .drop) -> Int {
        guard let folder = folderURL() else { return 0 }
        let fileManager = FileManager.default
        guard let urls = try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        let candidates = urls
            .filter { packageExtensions.contains($0.pathExtension.lowercased()) }
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !candidates.isEmpty else { return 0 }

        let key = markerKey(for: namespace)
        var processed = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        // Paquetes ya instalados en la biblioteca (por id): así no se duplica
        // algo que ya estaba (p. ej. importado antes a mano).
        var installedIDs = Set(PatchProjectLibrary.load(namespace: namespace).map(\.id))
        var installed = 0
        var changed = false

        for url in candidates {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? -1
            let identifier = "\(url.lastPathComponent)#\(size)"
            guard !processed.contains(identifier) else { continue }

            do {
                let data = try PatchProjectLibrary.readPackage(at: url)
                let summary = try PatchPackageCodec.inspect(data)

                if installedIDs.contains(summary.packageID) {
                    processed.insert(identifier)
                    changed = true
                    log("patchdrop: \(url.lastPathComponent) ya estaba instalado")
                    continue
                }

                let decoded: DecodedPatchPackage
                if let storedKey = try PatchKeyStore.load(for: summary) {
                    decoded = try PatchPackageCodec.decode(data, contentKey: storedKey)
                } else if summary.isPasswordProtected {
                    // Sin contraseña no se puede abrir: se deja para importarlo a mano.
                    log("patchdrop: \(url.lastPathComponent) tiene contraseña, se omite")
                    continue
                } else {
                    decoded = try PatchPackageCodec.decode(data, password: nil)
                }

                try PatchProjectLibrary.installImportedPackage(
                    data: data,
                    decoded: decoded,
                    summary: summary,
                    existingURL: nil,
                    namespace: namespace
                )
                installedIDs.insert(summary.packageID)
                processed.insert(identifier)
                changed = true
                installed += 1
                log("patchdrop: instalado \(url.lastPathComponent)")
            } catch {
                // Inválido o ilegible: no se marca como procesado (por si lo
                // terminan de copiar después) y no se borra.
                log("patchdrop: no se pudo importar \(url.lastPathComponent) — \(error.localizedDescription)")
            }
        }

        if changed {
            UserDefaults.standard.set(Array(processed), forKey: key)
        }
        if installed > 0 {
            log("patchdrop: \(installed) paquete(s) instalado(s) desde Documents/\(folderName)")
        }
        return installed
    }
}
