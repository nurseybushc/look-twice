/// Plays a script from start to end.
public func trace(of script: Script) async throws -> [Step] {
    let run = Run(script)
    do {
        var steps = [try await run.start()]
        for event in script.events { steps.append(try await run.play(event)) }
        await run.end()
        return steps
    } catch {
        await run.end()
        throw error
    }
}

/// One line of output for one line of input.
public func answer(to line: String) async -> String {
    do {
        return "\(JSON.object(["trace": .array(try await trace(of: Script(text: line)).map(\.json))]))"
    } catch {
        return "\(JSON.object(["error": .string((error as? Malformed)?.reason ?? "\(error)")]))"
    }
}
