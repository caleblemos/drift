# Contributing

Issues and pull requests are welcome. For anything big, open an issue first so we can agree on the shape.

- `swift test --package-path Kit` must pass, and the app must build with `DRIFT_LOCK` set to both `YES` and `NO`. CI checks both.
- If it changes how something looks, add a picture. `scripts/sim.sh` takes them with made-up data, never your own.
- Rules live in `DriftKit` with a test. Views only draw.
- Keep it small: no new dependencies unless there is no sane way around it.

**Adding something to the island:** put a transparent PNG in `art/things`, add a case to `Thing` and a goal in `Isle.swift`, give it a `Spot` in `Island.swift`, and run `swift scripts/make-art.swift`.

**Security:** if you find a way to read or redirect someone's entries, please report it privately through the repository's Security tab instead of an issue.
