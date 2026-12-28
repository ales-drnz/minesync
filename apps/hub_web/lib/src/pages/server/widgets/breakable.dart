// Addresses in narrow places.

/// [address] with room to go to a new line after a dot or before the port, never
/// inside a word. To show, not to copy.
String breakable(String address) => address.replaceAll('.', '.\u200B').replaceAll(':', '\u200B:');
