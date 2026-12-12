<!-- ZURAFFA-LAUNCH-PROMO (valid until Dec 1, 2026) -->
## 🦒 [Zuraffa Browser](https://zuraffa.com) — now live

<div align="center">
  <a href="https://zuraffa.com"><img src="https://zuraffa.com/img/zuraffa-browser-home.jpg" alt="Zuraffa Browser — 10 Browsers. One window." width="800"></a>
</div>

**[Zuraffa Browser](https://zuraffa.com)** — the multi-tasking browser for AI agents & humans — is live on the [Mac App Store](https://apps.apple.com/app/id6811352058).

🎁 **Launch offer: 6 months free with code `ZURAFFA`** — no credit card, no subscription, no payment. Redeem in-app until **Dec 1, 2026**.

---

# zuraffa_graphql

GraphQL capability for [Zuraffa](https://pub.dev/packages/zuraffa) — the GraphQL
client surface, schema-driven datasource generation, and `.gql` document
tooling.

This is an **optional companion package**: it carries the heavyweight
`graphql`/`gql` dependency stack so that core-only consumers stay lean
(issue [#1661](https://github.com/arrrrny/zuraffa/issues/1661)). In zuraffa
≤6.x these APIs lived in `package:zuraffa` itself — see the
[core CHANGELOG](https://github.com/arrrrny/zuraffa/blob/master/CHANGELOG.md)
for the full migration map.

## Features

- **Client wiring** — `GraphQLClientFactory`, `GraphQLClientProvider`,
  `SubscriptionStream<T>`, `GraphQLClientConfig`
- **Schema-driven codegen** — `DatasourceGenerator`, `DiGenerator`,
  `SliceOrchestrator`
- **`.gql` documents** — `GraphqlDocumentBuilder`, `DocumentsDartGenerator`,
  `NamingUtils`, `GqlFilePreserver`
- **Validation & commands** — `GraphQLValidator`, `GraphqlGenerateCommand`

## Install

```bash
dart pub add zuraffa_graphql
```

Requires `zuraffa_core: ^8.0.0-dev.33`.

## Usage

Enable the capability in your Zuraffa project:

```bash
zfa plugin enable graphql
```

Then import the surface you need:

```dart
import 'package:zuraffa_graphql/zuraffa_graphql.dart';
```

## Development

This repository is a standalone split from the core `zuraffa` monorepo
(issue [#1690](https://github.com/arrrrny/zuraffa/issues/1690) §4) with full
git history preserved. Its `pubspec.yaml` depends on the published
`zuraffa_core: ^8.0.0-dev.33` kernel and carries no local
`dependency_overrides`, so `dart pub get`, `dart analyze`, and `dart test`
run against pub.dev with no sibling checkout:

```bash
dart pub get
dart analyze
dart test -j 2
```

See [PUBLISH.md](PUBLISH.md) before releasing.

## Links

- [Repository](https://github.com/arrrrny/zuraffa_graphql)
- [Issue tracker](https://github.com/arrrrny/zuraffa_graphql/issues)
- [Zuraffa core](https://github.com/arrrrny/zuraffa) ·
  [zuraffa_core on pub.dev](https://pub.dev/packages/zuraffa_core)
