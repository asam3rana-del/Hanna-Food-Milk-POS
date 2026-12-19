/// Food Milk tables (DB v40): counter menu, ghar ka doodh (khata) aur gawala se doodh ki khareed.
///
/// Sab `CREATE ... IF NOT EXISTS` — naye install ([AppDatabase._onCreate]) aur purane DB ka upgrade (oldVersion < 40)
/// dono yahi list chalate hain. Ye tables sirf is device par hain (cloud sync mein nahi, backup mein hain); in se
/// banne wale bill, khareed, stock aur khata aam tareeqe se sync hote hain.
const foodMilkTablesSql = <String>[
  // Counter par kaunsa item kis hisse mein. section: 'food' | 'milk' | 'raw' (kacha maal, counter par nahi).
  '''
    CREATE TABLE IF NOT EXISTS fm_menu (
      barcode TEXT PRIMARY KEY NOT NULL,
      section TEXT NOT NULL DEFAULT 'food',
      halfPrice REAL NOT NULL DEFAULT 0,
      sortNo INTEGER NOT NULL DEFAULT 0
    )
  ''',
  // Ghar wale gahak: roz ka muqarar doodh. rate 0 = item ka apna rate.
  '''
    CREATE TABLE IF NOT EXISTS milk_customers (
      customerId INTEGER PRIMARY KEY NOT NULL,
      barcode TEXT NOT NULL,
      morningQty REAL NOT NULL DEFAULT 0,
      eveningQty REAL NOT NULL DEFAULT 0,
      rate REAL NOT NULL DEFAULT 0,
      address TEXT NOT NULL DEFAULT '',
      sortNo INTEGER NOT NULL DEFAULT 0,
      active INTEGER NOT NULL DEFAULT 1
    )
  ''',
  // Roz ki delivery: ek gahak + din + waqt = ek hi row. status 'given' (invoice ke saath) | 'naagha'.
  '''
    CREATE TABLE IF NOT EXISTS milk_deliveries (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      customerId INTEGER NOT NULL,
      day TEXT NOT NULL,
      shift TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'given',
      qty REAL NOT NULL DEFAULT 0,
      rate REAL NOT NULL DEFAULT 0,
      invoice TEXT NOT NULL DEFAULT '',
      createdBy TEXT NOT NULL DEFAULT '',
      createdAt INTEGER NOT NULL,
      UNIQUE(customerId, day, shift)
    )
  ''',
  'CREATE INDEX IF NOT EXISTS index_milk_deliveries_day ON milk_deliveries(day)',
  // Gawala / farm. mode: 'flat' | 'fat' | 'ts' (models/milk.dart).
  '''
    CREATE TABLE IF NOT EXISTS milk_suppliers (
      supplierId INTEGER PRIMARY KEY NOT NULL,
      barcode TEXT NOT NULL,
      mode TEXT NOT NULL DEFAULT 'flat',
      rate REAL NOT NULL DEFAULT 0,
      base REAL NOT NULL DEFAULT 0,
      active INTEGER NOT NULL DEFAULT 1
    )
  ''',
  '''
    CREATE TABLE IF NOT EXISTS milk_collections (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      supplierId INTEGER NOT NULL,
      day TEXT NOT NULL,
      shift TEXT NOT NULL,
      qty REAL NOT NULL,
      fat REAL NOT NULL DEFAULT 0,
      lr REAL NOT NULL DEFAULT 0,
      rate REAL NOT NULL,
      amount REAL NOT NULL,
      billNo TEXT NOT NULL,
      createdBy TEXT NOT NULL DEFAULT '',
      createdAt INTEGER NOT NULL
    )
  ''',
  'CREATE INDEX IF NOT EXISTS index_milk_collections_day ON milk_collections(day)',
  'CREATE INDEX IF NOT EXISTS index_milk_collections_supplier ON milk_collections(supplierId, day)',
];
