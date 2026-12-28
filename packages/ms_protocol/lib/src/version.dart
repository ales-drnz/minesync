/// Version of MineSync: the only place in the code that writes it. The hub, the
/// CLI, the app and the web hub show it and send it to one another. It must be
/// the one in `VERSION` at the root (`tools/check_version.sh`).
const String minesyncVersion = '0.1.8';
