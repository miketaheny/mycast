enum WindowTargetPolicy {
    static func permits(
        expectedProcess: Int32, applicationProcess: Int32?, windowProcess: Int32?, isTerminated: Bool?
    ) -> Bool {
        expectedProcess > 0 && applicationProcess == expectedProcess
            && windowProcess == expectedProcess && isTerminated == false
    }
}
