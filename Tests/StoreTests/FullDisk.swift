#if os(macOS)
import Foundation

/// Makes every write past this length of any file fail, or lifts the limit again. That is as close to a full disk as a
/// test comes without filling one. The limit holds for the whole process, so use it in an exit test only.
func limitFiles(to bytes: Int?) {
    // Without this the system ends the process instead of failing the write.
    signal(SIGXFSZ, SIG_IGN)
    var limit = rlimit()
    getrlimit(RLIMIT_FSIZE, &limit)
    limit.rlim_cur = bytes.map(rlim_t.init) ?? limit.rlim_max
    setrlimit(RLIMIT_FSIZE, &limit)
}
#endif
