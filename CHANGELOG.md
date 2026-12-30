# Changelog

All notable changes to shepherd-characters. Versions follow [Semantic Versioning](https://semver.org/).

## 1.1.1

### Changed
- Clients can't create entities while they are in the selector.
- The combat check does less work per hit, and none when `Switch.combatSeconds` is `0`.

## 1.1.0

### Added
- The staff log also posts who plays which character (`played`) and suspicious requests (`suspicious`).
- `canSwitch` asks shepherd-policejob, when it runs, whether the player may switch character.

### Changed
- The resource folder is now `shepherd-characters`. Exports are called with `exports['shepherd-characters']`.

## 1.0.0

First release.
