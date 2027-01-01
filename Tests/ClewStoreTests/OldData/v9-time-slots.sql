-- v9-time-slots, as Clew v1.5.0 wrote it (scripts/make-old-data.sh). Never edit.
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
INSERT INTO item VALUES('70CA106B-C378-4955-86FA-8E2467EDFB38','habit','Stretch',NULL,NULL,NULL,'{"type":"daily","v":1}','{"type":"none","v":1}','active',NULL,1.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":18,"minute":0,"minutes":30}');
INSERT INTO item VALUES('2C324D9B-1958-4245-AC7D-5492021B7E2F','habit','Gym',NULL,NULL,NULL,'{"days":[1,4],"type":"weekdays","v":1}','{"type":"none","v":1}','active',NULL,2.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('6A6A8803-31E5-434A-9143-7A8A4295B12D','goal','Read 30 pages',NULL,NULL,NULL,'{"type":"daily","v":1}','{"target":30,"type":"counter","v":1}','active',NULL,3.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":20,"minute":0,"minutes":60}');
INSERT INTO item VALUES('B2B1A1EC-2C97-4F7A-A433-F1BC46547D83','goal','Short round',NULL,NULL,NULL,'{"type":"daily","v":1}','{"target":2,"type":"counter","v":1}','active',NULL,4.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('4ECC67B3-21A3-4DB1-A0E6-B196C0C95EC9','goal','Write a letter',NULL,NULL,NULL,'{"type":"daily","v":1}','{"target":1,"type":"counter","v":1}','active',NULL,5.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('DBE5E87F-E3CA-41A7-89B2-E3948BA31E2A','habit','Stand up',NULL,NULL,NULL,'{"type":"daily","v":1}','{"type":"none","v":1}','active',NULL,6.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed','{"hour":11,"minute":0,"minutes":15}');
INSERT INTO item VALUES('96F3D80E-8615-4B20-96ED-A88A3FD58C42','once','Pay rent',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',7.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('155442CC-8E81-4E29-9D05-9CC8AA16DB9E','once','Call Anna',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',8.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('CAB88804-3A32-42CD-B53F-3F7CB72D961B','once','Write the intro',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',9.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('B5C76BB4-1C42-4BEF-A353-6895EC082F8D','once','Prepare the talk',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',10.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('57B432E0-ECB6-43B8-8538-DB25D09F6199','once','Learn piano',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,11.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('242CDCF4-373C-4EA8-BA66-F9AF910C66BC','link','A page about birds','https://example.com/birds',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,12.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'fetched',NULL);
INSERT INTO item VALUES('AC3FAC73-71F9-45E7-90A9-6A423966BE2D','link','example.com/team/plan-b','https://example.com/team/plan-b',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,13.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('9C81181C-4E51-4745-A41E-062E8675576C','link','Fish, for the aquarium','https://example.com/fish',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,14.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('F52EE3EA-F691-4BE1-8021-2A692DE01635','once','An old idea',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,15.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','2026-11-02 14:00:00.000','typed',NULL);
INSERT INTO item VALUES('EBE91943-9B8E-4B54-866E-B701F1EE5831','once','Tidy the desk',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','active','2026-11-02',16.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('61E89A6D-03CA-49EB-ABBB-DF4D8BBF342F','once','Water the plants',NULL,NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,18.0,'user',NULL,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,'typed',NULL);
INSERT INTO item VALUES('0A59263F-866B-402B-9553-01609646F60B','link','How bridges stand','https://www.youtube.com/watch?v=aaaaaaaaaaa',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,19.0,'extension.youtube','aaaaaaaaaaa','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL);
INSERT INTO item VALUES('6A059B05-1A3B-487A-931C-3994BCE3D5DA','link','Bread in a day','https://www.youtube.com/watch?v=bbbbbbbbbbb',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,20.0,'extension.youtube','bbbbbbbbbbb','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL);
INSERT INTO item VALUES('052868A9-E5B8-4342-A247-C05475FC04C0','link','A post to read','https://x.com/i/status/1000000000000000001',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,21.0,'extension.x','1000000000000000001','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL);
INSERT INTO item VALUES('13278810-6DB8-49F6-AD81-F280028242EF','link','A post let go','https://x.com/i/status/1000000000000000002',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,22.0,'extension.x','1000000000000000002','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000','fetched',NULL);
INSERT INTO item VALUES('61D8EF2F-922C-4292-BDA5-CF62DB7547EF','link','A post that came back','https://x.com/i/status/1000000000000000003',NULL,NULL,'{"type":"unscheduled","v":1}','{"type":"none","v":1}','later',NULL,23.0,'extension.x','1000000000000000003','2026-11-02 14:45:00.000','2026-11-02 14:45:00.000',NULL,'fetched',NULL);
CREATE TABLE plan (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    source    TEXT NOT NULL,
    voidedAt  DATETIME
);
INSERT INTO "plan" VALUES('FA458A98-2127-4552-B5BA-A303FC132548','61E89A6D-03CA-49EB-ABBB-DF4D8BBF342F','2026-11-02','2026-11-02 14:00:00.000','user',NULL);
CREATE TABLE goalRound (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    startedAt  DATETIME NOT NULL,
    localDay   TEXT NOT NULL,
    target     INTEGER NOT NULL CHECK (target >= 1),
    source     TEXT NOT NULL,
    voidedAt   DATETIME
);
INSERT INTO goalRound VALUES('D1520FF0-D5F1-48A3-9DFE-15567E730288','B2B1A1EC-2C97-4F7A-A433-F1BC46547D83','2026-11-02 14:41:00.000','2026-11-02',2,'user',NULL);
CREATE TABLE reminder (
    id         TEXT PRIMARY KEY NOT NULL,
    itemId     TEXT NOT NULL REFERENCES item(id),
    hour       INTEGER NOT NULL CHECK (hour BETWEEN 0 AND 23),
    minute     INTEGER NOT NULL CHECK (minute BETWEEN 0 AND 59),
    enabled    BOOLEAN NOT NULL,
    updatedAt  DATETIME NOT NULL,
    deletedAt  DATETIME
);
INSERT INTO reminder VALUES('4D77FCE8-C587-45E5-82EF-3C2ABE9FC0CD','70CA106B-C378-4955-86FA-8E2467EDFB38',9,30,1,'2026-11-02 14:00:00.000',NULL);
INSERT INTO reminder VALUES('50A2FF36-ADC5-462E-A48B-0087339F487F','96F3D80E-8615-4B20-96ED-A88A3FD58C42',20,15,1,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000');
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
INSERT INTO laterReview VALUES('D12254A0-4B53-41AE-AA2F-5C0248981E44','13278810-6DB8-49F6-AD81-F280028242EF','letGo','2026-11-02 14:45:00.000','2026-11-02','extension.x',NULL);
INSERT INTO laterReview VALUES('F3AE0D9D-C68C-4D9A-B8E8-E23E4EFD7656','61D8EF2F-922C-4292-BDA5-CF62DB7547EF','letGo','2026-11-02 14:45:00.000','2026-11-02','extension.x','2026-11-02 14:45:00.000');
INSERT INTO laterReview VALUES('3E24E2FC-ECC1-4ADF-B5D0-9A4F13FF07CD','57B432E0-ECB6-43B8-8538-DB25D09F6199','keep','2026-11-02 14:45:00.000','2026-11-02','user',NULL);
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
INSERT INTO checkIn VALUES('39788378-829B-4864-9176-DBAD9B5DB7D7','96F3D80E-8615-4B20-96ED-A88A3FD58C42','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,5,'2026-11-02 14:30:00.000','user',NULL,NULL);
INSERT INTO checkIn VALUES('FE050FEE-36D2-4921-B175-DE14812EC1F3','2C324D9B-1958-4245-AC7D-5492021B7E2F','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('3A955A40-660E-4A09-9ABB-62224CDF3114','155442CC-8E81-4E29-9D05-9CC8AA16DB9E','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user','2026-11-02 14:40:00.000','undo');
INSERT INTO checkIn VALUES('9D816CE0-9DB2-4D8C-8250-2C5DC9A0E265','4ECC67B3-21A3-4DB1-A0E6-B196C0C95EC9','2026-11-02','2026-11-02 14:30:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('1DFE0C1C-E2FF-4DA7-9A4B-629D5E271540','6A6A8803-31E5-434A-9143-7A8A4295B12D','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('71BC02FA-47CB-4E2B-8C91-CCCF28BB17E4','6A6A8803-31E5-434A-9143-7A8A4295B12D','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('BD182F02-CA2F-43C3-B706-B2BFBB9B5512','6A6A8803-31E5-434A-9143-7A8A4295B12D','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('8A6BA624-CB3B-40A8-9EED-3778D9A3A879','B2B1A1EC-2C97-4F7A-A433-F1BC46547D83','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('C4333BCC-1E27-4E6F-937E-0ACFD014A700','B2B1A1EC-2C97-4F7A-A433-F1BC46547D83','2026-11-02','2026-11-02 14:40:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('6DDA32D4-BD32-4AC8-9B23-13608D134DAF','B2B1A1EC-2C97-4F7A-A433-F1BC46547D83','2026-11-02','2026-11-02 14:42:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
INSERT INTO checkIn VALUES('9E8A89C9-BA17-4376-9E2A-46ACEFFA7EC6','13278810-6DB8-49F6-AD81-F280028242EF','2026-11-02','2026-11-02 14:45:00.000','America/New_York',1,NULL,NULL,'extension.x',NULL,NULL);
INSERT INTO checkIn VALUES('2E462F18-6D93-433D-B0F8-1CCA20CF88E3','61D8EF2F-922C-4292-BDA5-CF62DB7547EF','2026-11-02','2026-11-02 14:45:00.000','America/New_York',1,NULL,NULL,'extension.x','2026-11-02 14:45:00.000','back on the list');
INSERT INTO checkIn VALUES('130EFDCF-C142-4537-9D61-F3FD58F847C4','CAB88804-3A32-42CD-B53F-3F7CB72D961B','2026-11-02','2026-11-02 16:00:00.000','America/New_York',1,NULL,NULL,'timeline',NULL,NULL);
INSERT INTO checkIn VALUES('91060E2E-CE12-47AC-BE61-3429027D076A','70CA106B-C378-4955-86FA-8E2467EDFB38','2026-11-03','2026-11-03 14:00:00.000','America/New_York',1,NULL,NULL,'user',NULL,NULL);
CREATE TABLE watchProgress (
    itemId      TEXT PRIMARY KEY NOT NULL REFERENCES item(id),
    fraction    REAL NOT NULL CHECK (fraction BETWEEN 0 AND 1),
    observedAt  DATETIME NOT NULL,
    source      TEXT NOT NULL
);
INSERT INTO watchProgress VALUES('0A59263F-866B-402B-9553-01609646F60B',0.4000000000000000222,'2026-11-02 14:45:00.000','extension.youtube');
CREATE TABLE focusSession (
    id        TEXT PRIMARY KEY NOT NULL,
    itemId    TEXT NOT NULL REFERENCES item(id),
    localDay  TEXT NOT NULL,
    at        DATETIME NOT NULL,
    minutes   INTEGER NOT NULL CHECK (minutes BETWEEN 1 AND 720),
    kind      TEXT NOT NULL CHECK (kind IN ('timer', 'manual')),
    voidedAt  DATETIME
);
INSERT INTO focusSession VALUES('82373692-21AB-4097-B7E9-26965D1B3115','96F3D80E-8615-4B20-96ED-A88A3FD58C42','2026-11-02','2026-11-02 14:42:00.000',25,'manual',NULL);
INSERT INTO focusSession VALUES('26A94496-2F81-40DD-AEA4-EEB8B1DBCA3B','96F3D80E-8615-4B20-96ED-A88A3FD58C42','2026-11-02','2026-11-02 14:45:00.000',90,'manual','2026-11-02 14:45:00.000');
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
INSERT INTO timeBlock VALUES('DACBDE67-566A-4133-9E2B-7702700F4C2C','CAB88804-3A32-42CD-B53F-3F7CB72D961B','2026-11-02','2026-11-02 15:00:00.000',45,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000','130EFDCF-C142-4537-9D61-F3FD58F847C4',NULL,NULL,'hand',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('7EF689AF-F947-4A12-BD7A-280E9CF7BE33','2C324D9B-1958-4245-AC7D-5492021B7E2F','2026-11-02','2026-11-02 15:30:00.000',15,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000',NULL,NULL,NULL,'hand',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('C977903D-D610-4C55-86AA-2EA131120371','B2B1A1EC-2C97-4F7A-A433-F1BC46547D83','2026-11-02','2026-11-02 15:45:00.000',15,'2026-11-02 14:00:00.000','2026-11-02 16:00:00.000','2026-11-02 16:00:00.000',NULL,'8A6BA624-CB3B-40A8-9EED-3778D9A3A879',NULL,'hand',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('D1DABC10-2520-45DF-B619-FF5715712D4F','4ECC67B3-21A3-4DB1-A0E6-B196C0C95EC9','2026-11-02','2026-11-03 01:00:00.000',30,'2026-11-02 14:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'hand',NULL,NULL,'2026-11-02 16:00:00.000');
INSERT INTO timeBlock VALUES('80A6C560-57C9-4428-B252-545824151B95','EBE91943-9B8E-4B54-866E-B701F1EE5831','2026-11-02','2026-11-02 21:30:00.000',30,'2026-11-02 14:00:00.000','2026-11-02 14:00:00.000',NULL,NULL,NULL,'2026-11-02 14:00:00.000','hand','2026-11-02 14:00:00.000',NULL,NULL);
INSERT INTO timeBlock VALUES('F404D31E-5CA3-49E1-932B-756B224BAA4F','70CA106B-C378-4955-86FA-8E2467EDFB38','2026-11-02','2026-11-02 23:00:00.000',30,'2026-11-02 16:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'slot',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('681C9A32-7F9C-4D0A-B520-BBF0D2A9101C','6A6A8803-31E5-434A-9143-7A8A4295B12D','2026-11-02','2026-11-03 01:00:00.000',60,'2026-11-02 16:00:00.000','2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,'slot',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('1FD6BA5A-3721-44DB-9C22-DAEB79ABD5E3','70CA106B-C378-4955-86FA-8E2467EDFB38','2026-11-03','2026-11-03 23:00:00.000',30,'2026-11-03 14:00:00.000','2026-11-03 14:00:00.000',NULL,NULL,NULL,NULL,'slot',NULL,NULL,NULL);
INSERT INTO timeBlock VALUES('EA881BF7-9826-4126-892B-938BF537FDAB','6A6A8803-31E5-434A-9143-7A8A4295B12D','2026-11-03','2026-11-04 02:00:00.000',60,'2026-11-03 14:00:00.000','2026-11-03 17:00:00.000',NULL,NULL,NULL,NULL,'slot','2026-11-03 17:00:00.000',NULL,NULL);
INSERT INTO timeBlock VALUES('390AFBD3-72C0-403D-948D-6747E5AE73B7','DBE5E87F-E3CA-41A7-89B2-E3948BA31E2A','2026-11-03','2026-11-03 16:00:00.000',15,'2026-11-03 14:00:00.000','2026-11-03 17:00:00.000',NULL,NULL,NULL,NULL,'slot',NULL,'2026-11-03 17:00:00.000',NULL);
CREATE TRIGGER item_no_delete BEFORE DELETE ON item
BEGIN SELECT RAISE(ABORT, 'items are soft-deleted, never deleted'); END;
CREATE TRIGGER plan_no_delete BEFORE DELETE ON plan
BEGIN SELECT RAISE(ABORT, 'facts are never deleted'); END;
CREATE TRIGGER plan_substance_immutable BEFORE UPDATE ON plan
WHEN NEW.id IS NOT OLD.id OR NEW.itemId IS NOT OLD.itemId
  OR NEW.localDay IS NOT OLD.localDay OR NEW.at IS NOT OLD.at
  OR NEW.source IS NOT OLD.source
BEGIN SELECT RAISE(ABORT, 'fact substance is immutable'); END;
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
