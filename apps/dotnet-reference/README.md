# Item 11 — .NET Core API: REFERENCE ONLY

This sandbox cannot reach NuGet, so this could not be built/tested here.
Pattern below optimizes layer caching by restoring packages (the slow,
network-bound step) before copying the rest of the source.
