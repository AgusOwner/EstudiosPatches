import SwiftUI
import UIKit
import Security

// MARK: - Configurable texts ------------------------------------------------
// The build workflow replaces these defaults at compile time so each reseller
// can set their own copy from the web panel. Keep the enum name and the static-
// let names stable — the regex in web-build.yml matches them literally.
enum LicenseScreenConfig {
    static let title          = "Acceso privado"
    static let subtitle       = "Introduce tu licencia para continuar."
    static let buttonText     = "CONTINUAR"
    static let communityText  = "COMUNIDAD OFICIAL"
    static let communityLink  = "https://discord.gg/jHbXFA3z8N"
    static let communityIcon  = "bubble.left.and.bubble.right.fill"
    static let securityText   = "La licencia se valida de forma segura."
}

// MARK: - Keychain / validation store ----------------------------------------

enum LicenseStore {
    private static let key = "argent.license.validated"
    private static let lastCheckKey = "argent.license.lastCheck"
    private static let keychainAccount = "argent.license.key"
    private static let maxSeenKey = "argent.license.maxSeen"
    /// Sin conexion se deja usar la app hasta este tiempo desde la ultima
    /// verificacion correcta; pasado eso se vuelve a pedir internet.
    static let offlineGrace: TimeInterval = 72 * 3600

    /// Solo cuenta como desbloqueada si ademas hay una licencia guardada que
    /// se pueda volver a verificar (instalaciones viejas la piden otra vez).
    static var isValidated: Bool {
        get { UserDefaults.standard.bool(forKey: key) && savedKey != nil }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static var savedKey: String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(key value: String) {
        SecItemDelete(baseQuery() as CFDictionary)
        var query = baseQuery()
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(query as CFDictionary, nil)
        isValidated = true
        markChecked()
    }

    static func markChecked() {
        let now = Date().timeIntervalSince1970
        UserDefaults.standard.set(now, forKey: lastCheckKey)
        UserDefaults.standard.set(max(now, UserDefaults.standard.double(forKey: maxSeenKey)), forKey: maxSeenKey)
    }

    /// Sin internet: ya se acabo el margen? Tambien cuenta como vencido si el
    /// reloj del telefono se movio hacia atras (para estirar el margen).
    static var offlineGraceExpired: Bool {
        let now = Date().timeIntervalSince1970
        let defaults = UserDefaults.standard
        let maxSeen = defaults.double(forKey: maxSeenKey)
        let clockWentBack = maxSeen > 0 && now < maxSeen - 300
        defaults.set(max(now, maxSeen), forKey: maxSeenKey)
        let last = defaults.double(forKey: lastCheckKey)
        guard last > 0 else { return true }
        return clockWentBack || now - last > offlineGrace
    }

    /// Quita el desbloqueo y la licencia guardada (vencio, la pausaron, etc.).
    static func revoke() {
        UserDefaults.standard.set(false, forKey: key)
        UserDefaults.standard.removeObject(forKey: lastCheckKey)
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "argent.license",
            kSecAttrAccount as String: keychainAccount
        ]
    }
}

// MARK: - Glass-morphism license gate ----------------------------------------

struct LicenseGateView: View {
    /// Aviso al volver a la pantalla por una licencia vencida/pausada.
    var initialMessage: String? = nil
    var onUnlocked: () -> Void

    @State private var keyText: String = ""
    @State private var isChecking = false
    @State private var errorMessage: String?

    // Animation states
    @State private var animateGradient = false
    @State private var showContent = false

    var body: some View {
        // El fondo va en .background (no dentro de un ZStack): sus círculos de
        // 400-500 pt NO deben influir en el ancho del contenido, si no la
        // tarjeta se sale de la pantalla por ambos lados.
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                Spacer(minLength: 60)

                // App logo
                AppLogo(size: 80)
                    .shadow(color: AppTheme.accent.opacity(0.5), radius: 16, y: 4)
                    .padding(.bottom, 8)

                Text(AppBranding.name.uppercased())
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                    .tracking(6)
                    .padding(.bottom, 32)

                // ── Glass card ───────────────────────────────────
                glassCard
                    .padding(.horizontal, 24)

                Spacer(minLength: 40)
            }
            // Reserva espacio vacío abajo: los dos Spacer se reparten el resto
            // y el bloque (logo + tarjeta) sube ~45 pt en vez de quedar al centro.
            .padding(.bottom, 90)
            .frame(maxWidth: .infinity)
            .frame(minHeight: UIScreen.main.bounds.height)
        }
        .background(atmosphericBackground.ignoresSafeArea())
        .onAppear {
            if errorMessage == nil { errorMessage = initialMessage }
            withAnimation(.easeOut(duration: 0.6).delay(0.1)) {
                showContent = true
            }
            withAnimation(.linear(duration: 6).repeatForever(autoreverses: true)) {
                animateGradient = true
            }
        }
    }

    // MARK: - Atmospheric background

    private var atmosphericBackground: some View {
        ZStack {
            // Base dark
            Color.black.ignoresSafeArea()

            // Animated red/purple gradient orbs
            Circle()
                .fill(
                    RadialGradient(
                        colors: [AppTheme.accent.opacity(0.3), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 300
                    )
                )
                .frame(width: 500, height: 500)
                .offset(x: animateGradient ? 80 : -80, y: animateGradient ? -200 : -160)
                .blur(radius: 80)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [AppTheme.accent.opacity(0.15), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 250
                    )
                )
                .frame(width: 400, height: 400)
                .offset(x: animateGradient ? -60 : 60, y: animateGradient ? 300 : 260)
                .blur(radius: 60)

            // Subtle noise overlay
            Color.white.opacity(0.015).ignoresSafeArea()
        }
    }

    // MARK: - Glass card

    private var glassCard: some View {
        VStack(spacing: 20) {
            // ACCESS CONTROL label
            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text("ACCESS CONTROL")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(2)
            }
            .foregroundStyle(AppTheme.accent.opacity(0.8))
            .padding(.top, 4)

            // Title
            Text(LicenseScreenConfig.title)
                .font(.system(size: 24, weight: .bold, design: .default))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            // Subtitle
            Text(LicenseScreenConfig.subtitle)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)

            // ── License key field ────────────────────────────────
            VStack(alignment: .leading, spacing: 8) {
                Text("LICENSE KEY")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.4))
                    .tracking(1.5)

                HStack(spacing: 10) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.accent.opacity(0.6))

                    SecureField("", text: $keyText)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .foregroundStyle(.white)
                        .font(.system(size: 15, weight: .medium, design: .monospaced))
                        .tint(AppTheme.accent)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            keyText.isEmpty
                                ? Color.white.opacity(0.1)
                                : AppTheme.accent.opacity(0.4),
                            lineWidth: 1
                        )
                )
            }

            // ── Error message ────────────────────────────────────
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(uiColor: UIColor(red: 1, green: 0.35, blue: 0.35, alpha: 1)))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 4)
            }

            // ── Continue button ──────────────────────────────────
            Button {
                validate()
            } label: {
                HStack(spacing: 8) {
                    if isChecking {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text(LicenseScreenConfig.buttonText)
                            .font(.system(size: 15, weight: .bold))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 13, weight: .bold))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    LinearGradient(
                        colors: [
                            AppTheme.accent,
                            AppTheme.accent.opacity(0.7)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: AppTheme.accent.opacity(0.3), radius: 8, y: 4)
            }
            .disabled(keyText.isEmpty || isChecking)
            .opacity(keyText.isEmpty ? 0.6 : 1)

            // ── Community button ─────────────────────────────────
            Button {
                openCommunity()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: LicenseScreenConfig.communityIcon)
                        .font(.system(size: 14, weight: .medium))
                    Text(LicenseScreenConfig.communityText)
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .bold))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .foregroundStyle(AppTheme.accent)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppTheme.accent.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AppTheme.accent.opacity(0.2), lineWidth: 1)
                )
            }

            // ── Security badge ───────────────────────────────────
            HStack(spacing: 6) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 12, weight: .medium))
                Text(LicenseScreenConfig.securityText)
                    .font(.system(size: 12, weight: .regular))
            }
            .foregroundStyle(.white.opacity(0.35))
            .padding(.top, 4)
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.15),
                            Color.white.opacity(0.05),
                            Color.clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
        .opacity(showContent ? 1 : 0)
        .offset(y: showContent ? 0 : 20)
    }

    // MARK: - Actions (unchanged logic)

    private func openCommunity() {
        guard let url = URL(string: LicenseScreenConfig.communityLink) else { return }
        UIApplication.shared.open(url)
    }

    private func validate() {
        errorMessage = nil
        isChecking = true
        Task {
            do {
                try await KeyAuthService.license(key: keyText)
                await MainActor.run {
                    isChecking = false
                    LicenseStore.save(key: keyText)
                    onUnlocked()
                }
            } catch {
                await MainActor.run {
                    isChecking = false
                    // TEMP diagnostics: shows the raw KeyAuth error so we can
                    // tell apart a network failure, an API rejection and a
                    // decoding error. Remove once licensing is confirmed working.
                    switch error {
                    case KeyAuthError.network(let detail):
                        errorMessage = "Red: \(detail)"
                    case KeyAuthError.api(let detail):
                        errorMessage = "KeyAuth: \(detail)"
                    case KeyAuthError.decoding:
                        errorMessage = "Respuesta no valida de KeyAuth (decoding)"
                    default:
                        errorMessage = "Error desconocido: \(error)"
                    }
                }
            }
        }
    }
}
