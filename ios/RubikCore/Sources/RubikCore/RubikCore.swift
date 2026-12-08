import CRubikCore

/// Swift entry point to the C++ core. All cube logic lives in the core; this layer only
/// translates between Swift types and the C interface in `core/include/rubik/rubik.h`.
public enum RubikCore {
    /// The core's C API version, "MAJOR.MINOR.PATCH".
    public static var apiVersion: String {
        String(cString: rubik_api_version_string())
    }
}
