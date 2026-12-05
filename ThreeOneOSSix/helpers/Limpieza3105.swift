import Foundation

enum Limpieza3105 {

    /// Limpia la caché temporal de la app.
    /// - Parameter masAntiguosDe: si se indica (en días), solo borra archivos
    ///   con más antigüedad que ese valor. Si es nil, borra todo lo temporal.
    /// - Returns: bytes liberados aproximadamente.
    @discardableResult
    static func limpiarCacheTemporal(masAntiguosDe dias: Int? = nil) -> Int64 {
        let fm = FileManager.default

        let carpetas: [URL] = [
            fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
            URL(fileURLWithPath: NSTemporaryDirectory())
        ].compactMap { $0 }

        let limite: Date? = dias.flatMap {
            Calendar.current.date(byAdding: .day, value: -$0, to: Date())
        }

        var bytesLiberados: Int64 = 0
        let claves: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]

        for carpeta in carpetas {
            let archivos = (try? fm.contentsOfDirectory(
                at: carpeta,
                includingPropertiesForKeys: claves,
                options: [.skipsHiddenFiles]
            )) ?? []

            for archivo in archivos {
                let valores = try? archivo.resourceValues(forKeys: Set(claves))

                // Si se pidió filtrar por antigüedad, respetar el límite
                if let limite = limite,
                   let modificado = valores?.contentModificationDate,
                   modificado > limite {
                    continue
                }

                let tamano = Int64(valores?.fileSize ?? 0)
                if (try? fm.removeItem(at: archivo)) != nil {
                    bytesLiberados += tamano
                }
            }
        }

        URLCache.shared.removeAllCachedResponses()
        return bytesLiberados
    }

    /// Texto legible del espacio liberado (ej. "12,4 MB").
    static func formatear(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
