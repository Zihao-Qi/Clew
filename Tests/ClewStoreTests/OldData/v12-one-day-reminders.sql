-- v12-one-day-reminders, as Clew v1.7.0 wrote it (scripts/make-old-data.sh). Never edit.
PRAGMA foreign_keys=OFF;
BEGIN TRANSACTION;
CREATE TABLE grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);
INSERT INTO grdb_migrations VALUES('v1');
INSERT INTO grdb_migrations VALUES('v2-rounds-titleOrigin');
INSERT INTO grdb_migrations VALUES('v3-reminders-settings');
INSERT INTO grdb_migrations VALUES('v4-later-reviews');
INSERT INTO grdb_migrations VALUES('v5-five-point-ratings');
INSERT INTO grdb_migrations VALUES('v6-watch-progress');
INSERT INTO grdb_migrations VALUES('v7-focus-sessions');
INSERT INTO grdb_migrations VALUES('v8-time-blocks');
INSERT INTO grdb_migrations VALUES('v9-time-slots');
INSERT INTO grdb_migrations VALUES('v10-plan-today-key');
INSERT INTO grdb_migrations VALUES('v11-goals-without-schedule');
INSERT INTO grdb_migrations VALUES('v12-one-day-reminders');
CREATE TABLE item (
    id          TEXT PRIMARY KEY NOT NULL,
    kind        TEXT NOT NULL CHECK (kind IN ('once', 'habit', 'goal', 'link')),
    title       TEXT NOT NULL,
    url         TEXT,
    note        TEXT,
    parentId    TEXT REFERENCES item(id),
    schedule    TEXT NOT NULL,   -- versioned JSON (Schedule)
    progress    TEXT NOT NULL,   -- versioned JSON (ProgressSpec)
    state       TEXT NOT NULL CHECK (state IN ('active', 'later', 'paused', 'archived')),
    plannedDay  TEXT,            -- YYYY-MM-DD
    sortKey     REAL NOT NULL,
    source      TEXT NOT NULL,
    externalRef TEXT,
    createdAt   DATETIME NOT NULL,
    updatedAt   DATETIME NOT NULL,
    deletedAt   DATETIME
, titleOrigin TEXT NOT NULL DEFAULT 'typed'
    CHECK (titleOrigin IN ('typed', 'fetched')), slot TEXT);
INSERT INTO item VALUES('B6545B9F-F645-4CA8-9096-391EC8B108A7','habit','Stretch',NULL,NULL,NULL,'{"type":"daily","v":1}','{"type":"none","v":1}','active',NULL,1.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":18,"minute":0,"minutes":30}');
INSERT INTO item VALUES('C7378F76-7596-477A-8159-3C769B43B551','habit','Gym',NULL,NULL,NULL,'{"days":[1,4],"type":"weekdays","v":1}','{"type":"none","v":1}','active',NULL,2.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('2CC5A462-196A-4EDF-AF3F-9313BE01E5CF','goal','Read 30 pages',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":30,"type":"counter","v":1}','active',NULL,3.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('9F0A6899-5260-446E-8547-D3AA7233A0D1','goal','Short round',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":2,"type":"counter","v":1}','active',NULL,4.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('C26650D2-90B3-405C-881F-D0FFD6F413AC','goal','Write a letter',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"target":1,"type":"counter","v":1}','active',NULL,5.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('D9DCABED-FA4A-49C3-9A26-F5454729AE68','habit','Stand up',NULL,NULL,NULL,'{"type":"daily","v":1}','{"type":"none","v":1}','active',NULL,6.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":11,"minute":0,"minutes":15}');
INSERT INTO item VALUES('CCFBFCA5-C657-490E-A6FE-2304B3D35428','once','Pay rent',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',7.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('9ACE9924-DA35-4DEF-991B-3DC598A08C1B','once','Call Anna',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',8.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('3D4B7427-3022-4F26-A298-15FA0DB53322','once','Write the intro',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',9.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('9E22D023-9A0F-4DEC-83D6-ECF48471FAB0','once','Prepare the talk',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',10.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('B5F44C11-9D20-468A-82DE-E5872306E6CF','once','Learn piano',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,11.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('6AC6B339-4D54-46EA-8A35-0A9BE5B20B60','link','A page about birds','https://example.com/birds',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,12.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'fetched',NULL);
INSERT INTO item VALUES('591392AD-469A-4EE3-98B5-C66C0FAB4F0D','link','example.com/team/plan-b','https://example.com/team/plan-b',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,13.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('1088E7AF-BED3-4532-BF85-0C14642540F1','link','Fish, for the aquarium','https://example.com/fish',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,14.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('3AF932E9-D3E5-42DF-9A7B-7FFB574C74D9','once','An old idea',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,15.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','typed',NULL);
INSERT INTO item VALUES('AA8A29C5-9B16-4BC4-8792-325DE4DA7C02','once','Tidy the desk',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',16.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('CB996FF5-F091-4B54-BE8B-80637A2F906C','once','Water the plants',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,17.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('C6CBA22E-D6E3-4B10-BAAE-59559F7B25BA','link','How bridges stand','https://www.youtube.com/watch?v=aaaaaaaaaaa',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,18.0,'extension.youtube','aaaaaaaaaaa','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL);
INSERT INTO item VALUES('A005B482-34A9-44A8-9A73-43159F0E9E2B','link','Bread in a day','https://www.youtube.com/watch?v=bbbbbbbbbbb',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,19.0,'extension.youtube','bbbbbbbbbbb','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL);
INSERT INTO item VALUES('4A3BAD23-A7BE-4737-A5B0-71106423AA2E','link','A post to read','https://x.com/i/status/1000000000000000001',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,20.0,'extension.x','1000000000000000001','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL);
INSERT INTO item VALUES('352674F0-6E94-4BD5-B6E1-6DC86BE51F13','link','A post let go','https://x.com/i/status/1000000000000000002',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,21.0,'extension.x','1000000000000000002','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000','fetched',NULL);
INSERT INTO item VALUES('62923210-EEBC-4AA9-B9EB-A9065FD2005B','link','A post that came back','https://x.com/i/status/1000000000000000003',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,22.0,'extension.x','1000000000000000003','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL);
CREATE TABLE plan (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    source    TEXT NOT NULL,
    voidedAt  DATETIME
, todaySortKey REAL);
INSERT INTO "plan" VALUES('7100105C-950F-40A7-80C4-F84862F6DBDC','2CC5A462-196A-4EDF-AF3F-9313BE01E5CF','2026-11-02','2026-11-02 14:00:00.000','user',NULL,3.0);
INSERT INTO "plan" VALUES('E00F8B2D-84E8-4E55-8AE8-F8331E4142E9','9F0A6899-5260-446E-8547-D3AA7233A0D1','2026-11-02','2026-11-02 14:00:00.000','user',NULL,4.0);
INSERT INTO "plan" VALUES('0967B5C7-D3A6-439F-93B4-62D9AAB84059','C26650D2-90B3-405C-881F-D0FFD6F413AC','2026-11-02','2026-11-02 14:00:00.000','user',NULL,5.0);
INSERT INTO "plan" VALUES('9102B83D-4F59-461D-8CD1-3FB9C5AE8DA6','CB996FF5-F091-4B54-BE8B-80637A2F906C','2026-11-02','2026-11-02 14:00:00.000','user','2026-11-02 14:00:00.000',17.0);
INSERT INTO "plan" VALUES('8B280D3A-6DB1-42A4-AB28-4AA56710BB6E','2CC5A462-196A-4EDF-AF3F-9313BE01E5CF','2026-11-03','2026-11-03 14:00:00.000','user',NULL,17.0);
CREATE TABLE goalRound (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    startedAt  DATETIME NOT NULL,
    localDay   TEXT NOT NULL,
    target     INTEGER NOT NULL CHECK (target >= 1),
    source     TEXT NOT NULL,
    voidedAt   DATETIME
);
INSERT INTO goalRound VALUES('1FBB06AD-38EA-4E7E-ADE7-53ED45E7E943','9F0A6899-5260-446E-8547-D3AA7233A0D1','2026-11-02 14:41:00.000','2026-11-02',2,'user',NULL);
CREATE TABLE reminder (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    hour       INTEGER NOT NULL CHECK (hour BETWEEN 0 AND 23),
    minute     INTEGER NOT NULL CHECK (minute BETWEEN 0 AND 59),
    enabled    BOOLEAN NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
, day TEXT);
INSERT INTO reminder VALUES('F8A5356F-39A9-45CB-85AD-D2BCDAC51B57','B6545B9F-F645-4CA8-9096-391EC8B108A7',9,30,1,'2026-11-02 14:00:00.000',NULL,NULL);
INSERT INTO reminder VALUES('970F06AB-B62E-4344-95D9-79E59F3D88A0','CCFBFCA5-C657-490E-A6FE-2304B3D35428',20,15,1,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL);
INSERT INTO reminder VALUES('78808B82-D4E7-4073-B9BD-BB5E2871CEDE','AA8A29C5-9B16-4BC4-8792-325DE4DA7C02',19,0,1,'2026-11-02 14:00:00.000',NULL,'2026-11-02');
CREATE TABLE settings (
    key        TEXT PRIMARY KEY NOT NULL,
    value      TEXT NOT NULL,   -- JSON
    updatedAt  DATETIME NOT NULL
);
INSERT INTO settings VALUES('focusOffersBreak','false','2026-11-02 14:00:00.000');
INSERT INTO settings VALUES('ratingDots','true','2026-11-02 14:00:00.000');
INSERT INTO settings VALUES('listOrder.extension.youtube','["aaaaaaaaaaa","bbbbbbbbbbb"]','2026-11-02 14:45:00.000');
INSERT INTO settings VALUES('listOrder.extension.x','["1000000000000000003","1000000000000000001"]','2026-11-02 14:45:00.000');
CREATE TABLE laterReview (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    decision  TEXT NOT NULL CHECK (decision IN ('keep', 'letGo')),
    at        DATETIME NOT NULL,
    localDay  TEXT NOT NULL,
    source    TEXT NOT NULL,
    voidedAt  DATETIME
);
INSERT INTO laterReview VALUES('255B14B6-3575-43F7-92A8-29B3127B9602','352674F0-6E94-4BD5-B6E1-6DC86BE51F13','letGo','2026-11-02 14:45:00.000','2026-11-02','extension.x',NULL);
INSERT INTO laterReview VALUES('20DF6E49-5242-47F6-927A-07D85CACBEED','62923210-EEBC-4AA9-B9EB-A9065FD2005B','letGo','2026-11-02 14:45:00.000','2026-11-02','extension.x','2026-11-02 14:45:00.000');
CREATE TABLE IF NOT EXISTS "checkIn" (
    id          TEXT PRIMARY KEY NOT NULL,
    itemId      TEXT NOT NULL REFERENCES item(id),
    localDay    TEXT NOT NULL,
    at          DATETIME NOT NULL,
    timeZoneId  TEXT NOT NULL,
    amount      INTEGER NOT NULL DEFAULT 1 CHECK (amount >= 1),
    rating      INTEGER CHECK (rating BETWEEN 1 AND 5),
    ratedAt     DATETIME,
    source      TEXT NOT NULL,
    voidedAt    DATETIME,
    voidReason  TEXT
);
INSERT INTO checkIn VALUES('F4D0E8F1-F0D6-4C96-AD57-BE85A2DC6EBB','CCFBFCA5-C657-490E-A6FE-2304B3D35428','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,5,'2026-11-02 14:30:00.000','user',NULL,NULL);
INSERT INTO checkIn VALUES('1B5C220A-6E1E-4169-901E-43D447E6C8DA','C7378F76-7596-477A-8159-3C769B43B551','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('237F735F-2117-4FDB-B6B3-42DD1A73DA4E','9ACE9924-DA35-4DEF-991B-3DC598A08C1B','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user','2026-11-02 14:40:00.000','undo');
INSERT INTO checkIn VALUES('3576CE85-364D-4DCB-A9D8-CDCB5A12D303','C26650D2-90B3-405C-881F-D0FFD6F413AC','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('0CB6AEAF-6C87-4087-A16F-E437D2E4BC5A','2CC5A462-196A-4EDF-AF3F-9313BE01E5CF','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('DF081BD8-9EBD-4878-B0BA-2F3705A6643C','2CC5A462-196A-4EDF-AF3F-9313BE01E5CF','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('CEA0F655-44CD-48EA-BF9D-6E9FA1ADE9EF','2CC5A462-196A-4EDF-AF3F-9313BE01E5CF','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('A1676CD1-E032-4E77-816E-D9E4A0E154FF','9F0A6899-5260-446E-8547-D3AA7233A0D1','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('98C7B63E-0427-4467-98DB-37337F7A1670','9F0A6899-5260-446E-8547-D3AA7233A0D1','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('C1D3D18A-1A86-4618-97A5-8BB441799A79','9F0A6899-5260-446E-8547-D3AA7233A0D1','2026-11-02','2026-11-02 14:42:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('0E7839C8-5E05-4E77-A5B3-7B1E426B2A3C','352674F0-6E94-4BD5-B6E1-6DC86BE51F13','2026-11-02','2026-11-02 14:45:00.000','America/New_York',1,NULL,NULL,'extension.x',NULL,NULL);
INSERT INTO checkIn VALUES('7818EBB9-1719-4616-8D26-F3F7650A6EAD','62923210-EEBC-4AA9-B9EB-A9065FD2005B','2026-11-02','2026-11-02 14:45:00.000','America/New_York',1,NULL,NULL,'extension.x','2026-11-02 14:45:00.000','back on the list');
INSERT INTO checkIn VALUES('B527EC3F-4E68-46FA-8B7A-185FB95E10A8','3D4B7427-3022-4F26-A298-15FA0DB53322','2026-11-02','2026-11-02 16:00:00.000','America/New_York',1,NULL,NULL,'timeline',NULL,NULL);
INSERT INTO checkIn VALUES('00FD99C7-49B6-4A8F-A8DC-9380AA237143','B6545B9F-F645-4CA8-9096-391EC8B108A7','2026-11-03','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
CREATE TABLE watchProgress (
    itemId      TEXT PRIMARY KEY NOT NULL REFERENCES item(id),
    fraction    REAL NOT NULL CHECK (fraction BETWEEN 0 AND 1),
    observedAt  DATETIME NOT NULL,
    source      TEXT NOT NULL
);
INSERT INTO watchProgress VALUES('C6CBA22E-D6E3-4B10-BAAE-59559F7B25BA',0.4000000000000000222,'2026-11-02 14:45:00.000','extension.youtube');
CREATE TABLE focusSession (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    minutes   INTEGER NOT NULL CHECK (minutes BETWEEN 1 AND 720),
    kind      TEXT NOT NULL CHECK (kind IN ('timer', 'manual')),
    voidedAt  DATETIME
);
INSERT INTO focusSession VALUES('F613F31D-B9F1-4666-99B6-16B93E4B3E25','CCFBFCA5-C657-490E-A6FE-2304B3D35428','2026-11-02','2026-11-02 14:42:00.000',25,'manual',NULL);
INSERT INTO focusSession VALUES('AF9FA3EE-9B97-491B-B805-202E38995122','CCFBFCA5-C657-490E-A6FE-2304B3D35428','2026-11-02','2026-11-02 14:45:00.000',90,'manual','2026-11-02 14:45:00.000');
CREATE TABLE timeBlock (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    localDay   TEXT NOT NULL,
    start      DATETIME NOT NULL,
    minutes    INTEGER NOT NULL CHECK (minutes BETWEEN 15 AND 1500 AND minutes % 15 = 0),
    placedAt   DATETIME NOT NULL,
    updatedAt  DATETIME NOT NULL,
    decidedAt  DATETIME,
    tickId     TEXT REFERENCES checkIn(id),
    coverId    TEXT REFERENCES checkIn(id),
    removedAt  DATETIME
, origin TEXT NOT NULL DEFAULT 'hand' CHECK (origin IN ('hand', 'slot')), touchedAt DATETIME, askedAt DATETIME, releasedAt DATETIME);
INSERT INTO timeBlock VALUES('8BE704BC-67F9-45FF-9C12-7737ECF167D6','3D4B7427-3022-4F26-A298-15FA0DB53322','2026-11-02','2026-11-02 15:00:00.000',45,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000','B527EC3F-4E68-46FA-8B7A-185FB95E10A8',NULL,NULL,'hand',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('DFBD6265-0B1B-431C-AB5A-68C3DB7BEC82','C7378F76-7596-477A-8159-3C769B43B551','2026-11-02','2026-11-02 15:30:00.000',15,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000',NULL,NULL,NULL,'hand',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('ED8ADB18-21EA-4528-89B4-D46C39F1FCE9','9F0A6899-5260-446E-8547-D3AA7233A0D1','2026-11-02','2026-11-02 15:45:00.000',15,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000',NULL,'98C7B63E-0427-4467-98DB-37337F7A1670',NULL,'hand',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('1D70FF75-8296-4354-81EF-A552AA36B40B','C26650D2-90B3-405C-881F-D0FFD6F413AC','2026-11-02','2026-11-03 01:00:00.000',30,'2026-11-02 14:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'hand',NULL,NULL,'2026-11-02 16:00:00.000');
INSERT INTO timeBlock VALUES('ECA5B8DF-06A9-4455-97FF-58BE229C750D','AA8A29C5-9B16-4BC4-8792-325DE4DA7C02','2026-11-02','2026-11-02 21:30:00.000',30,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,NULL,NULL,'2026-11-02 14:00:00.000','hand','2026-11-02 14:00:00.000',NULL,NULL);
INSERT INTO timeBlock VALUES('5BB5345A-3DA9-4537-8C7F-C0EB0B738A27','B6545B9F-F645-4CA8-9096-391EC8B108A7','2026-11-02','2026-11-02 23:00:00.000',30,'2026-11-02 16:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'slot',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('8A0B75D3-3DBE-441A-B9EC-5ADA9E8CDA35','B6545B9F-F645-4CA8-9096-391EC8B108A7','2026-11-03','2026-11-03 23:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'slot',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('C93C747A-6927-4541-9B68-CFCE1FE99A1D','D9DCABED-FA4A-49C3-9A26-F5454729AE68','2026-11-03','2026-11-03 16:00:00.000',15,'2026-11-03 14:00:00.000','2026-11-03 17:00:00.000',NULL,NULL,NULL,NULL,'slot',NULL,'2026-11-03 17:00:00.000',NULL);
INSERT INTO timeBlock VALUES('6A9951D9-3537-414C-880E-0D2275CDB225','2CC5A462-196A-4EDF-AF3F-9313BE01E5CF','2026-11-03','2026-11-04 02:00:00.000',60,'2026-11-03 17:00:00.000','2026-11-03 17:00:00.000',NULL,NULL,NULL,NULL,'hand',NULL,NULL,NULL);
CREATE TRIGGER item_no_delete BEFORE DELETE ON item
BEGIN SELECT RAISE(ABORT, 'items are soft-deleted, never deleted'); END;
CREATE TRIGGER plan_no_delete BEFORE DELETE ON plan
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER plan_void_monotonic BEFORE UPDATE ON plan
WHEN OLD.voidedAt IS NOT NULL AND NEW.voidedAt IS NOT OLD.voidedAt
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER goalRound_no_delete BEFORE DELETE ON goalRound
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER goalRound_substance_immutable BEFORE UPDATE ON goalRound
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId
  OR NEW.startedAt IS NOT OLD.startedAt OR NEW.localDay IS NOT OLD.localDay
  OR NEW.target IS NOT OLD.target OR NEW.source IS NOT OLD.source
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER goalRound_void_monotonic BEFORE UPDATE ON goalRound
WHEN OLD.voidedAt IS NOT NULL AND NEW.voidedAt IS NOT OLD.voidedAt
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER reminder_no_delete BEFORE DELETE ON reminder
BEGIN SELECT RAISE(ABORT, 'reminders are soft-deleted, never deleted'); END;
CREATE TRIGGER laterReview_no_delete BEFORE DELETE ON laterReview
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER laterReview_substance_immutable BEFORE UPDATE ON laterReview
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId OR NEW.decision IS NOT OLD.decision
  OR NEW.at IS NOT OLD.at OR NEW.localDay IS NOT OLD.localDay OR NEW.source IS NOT OLD.source
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER laterReview_void_monotonic BEFORE UPDATE ON laterReview
WHEN OLD.voidedAt IS NOT NULL AND NEW.voidedAt IS NOT OLD.voidedAt
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER checkIn_no_delete BEFORE DELETE ON checkIn
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER checkIn_substance_immutable BEFORE UPDATE ON checkIn
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId
  OR NEW.localDay IS NOT OLD.localDay OR NEW.at IS NOT OLD.at
  OR NEW.timeZoneId IS NOT OLD.timeZoneId OR NEW.amount IS NOT OLD.amount
  OR NEW.source IS NOT OLD.source
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER checkIn_void_monotonic BEFORE UPDATE ON checkIn
WHEN OLD.voidedAt IS NOT NULL
  AND (NEW.voidedAt IS NOT OLD.voidedAt OR NEW.voidReason IS NOT OLD.voidReason)
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER focusSession_no_delete BEFORE DELETE ON focusSession
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER focusSession_substance_immutable BEFORE UPDATE ON focusSession
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId OR NEW.localDay IS NOT OLD.localDay
  OR NEW.at IS NOT OLD.at OR NEW.minutes IS NOT OLD.minutes OR NEW.kind IS NOT OLD.kind
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE TRIGGER focusSession_void_monotonic BEFORE UPDATE ON focusSession
WHEN OLD.voidedAt IS NOT NULL AND NEW.voidedAt IS NOT OLD.voidedAt
BEGIN SELECT RAISE(ABORT, 'voids are monotonic'); END;
CREATE TRIGGER timeBlock_no_delete BEFORE DELETE ON timeBlock
BEGIN SELECT RAISE(ABORT, 'time blocks are removed with a tombstone, never deleted'); END;
CREATE TRIGGER timeBlock_fixed BEFORE UPDATE ON timeBlock
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId OR NEW.localDay IS NOT OLD.localDay
  OR NEW.placedAt IS NOT OLD.placedAt
BEGIN SELECT RAISE(ABORT, 'a time block keeps its task, day and placing'); END;
CREATE TRIGGER plan_substance_immutable BEFORE UPDATE ON plan
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId
  OR NEW.localDay IS NOT OLD.localDay OR NEW.at IS NOT OLD.at
  OR NEW.source IS NOT OLD.source OR NEW.todaySortKey IS NOT OLD.todaySortKey
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
CREATE UNIQUE INDEX item_source_externalRef ON item(source, externalRef)
    WHERE externalRef IS NOT NULL;
CREATE INDEX item_state ON item(state) WHERE deletedAt IS NULL;
CREATE INDEX plan_item ON plan(itemId);
CREATE INDEX goalRound_item ON goalRound(itemId, startedAt);
CREATE UNIQUE INDEX reminder_item ON reminder(itemId) WHERE deletedAt IS NULL;
CREATE INDEX laterReview_item ON laterReview(itemId);
CREATE INDEX checkIn_item_day ON checkIn(itemId, localDay);
CREATE INDEX focusSession_item ON focusSession(itemId, localDay);
CREATE INDEX timeBlock_day ON timeBlock(localDay, start);
COMMIT;
