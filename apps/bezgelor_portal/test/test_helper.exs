# Database tests run when PostgreSQL is reachable (REQUIRE_DATABASE=1 makes that an error);
# client-data tests need the extracted client tables (BezgelorData.DataDir).
# See the Testing section of AGENTS.md.
{client_exclude, client_include} = BezgelorData.DataDir.test_tags()
# The store pages' tests are written against the designed catalog (fixed ids, prices and kinds), as the
# world's are; the retail catalog has its own test there.
Application.put_env(:bezgelor_world, :storefront_catalog, :designed)

BezgelorDb.DataCase.start_exunit(exclude: client_exclude, include: client_include)
