// External links that the app shows instead of acting on its own: Java is
// never downloaded automatically.

/// Eclipse Temurin download page for Java major [major].
String temurinUrl(int major) =>
    major > 0 ? 'https://adoptium.net/temurin/releases/?version=$major' : 'https://adoptium.net/';
