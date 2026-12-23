/// Raftaar ke index: saalon ka data ho to bhi report, wapsi, khata aur backup jaldi khulein. Inke baghair har bill ke
/// liye poori table parhi jati thi (1 lakh bills par Reports minton atakti thi). Data par koi asar nahi.
const dbIndexesSql = <String>[
  'CREATE INDEX IF NOT EXISTS index_sales_createdAt ON sales (createdAt)',
  'CREATE INDEX IF NOT EXISTS index_sales_customerId ON sales (customerId)',
  'CREATE INDEX IF NOT EXISTS index_sale_items_invoice ON sale_items (invoice)',
  'CREATE INDEX IF NOT EXISTS index_sale_items_barcode ON sale_items (barcode)',
  'CREATE INDEX IF NOT EXISTS index_purchases_createdAt ON purchases (createdAt)',
  'CREATE INDEX IF NOT EXISTS index_purchases_supplierId ON purchases (supplierId)',
  'CREATE INDEX IF NOT EXISTS index_purchase_items_billNo ON purchase_items (billNo)',
  'CREATE INDEX IF NOT EXISTS index_purchase_items_barcode ON purchase_items (barcode)',
  'CREATE INDEX IF NOT EXISTS index_payments_reference ON payments (reference)',
  'CREATE INDEX IF NOT EXISTS index_payments_billReference ON payments (billReference)',
  'CREATE INDEX IF NOT EXISTS index_payments_createdAt ON payments (createdAt)',
  'CREATE INDEX IF NOT EXISTS index_cash_transactions_reference ON cash_transactions (reference)',
  'CREATE INDEX IF NOT EXISTS index_cash_transactions_createdAt ON cash_transactions (createdAt)',
  'CREATE INDEX IF NOT EXISTS index_returns_reference ON returns (reference)',
  'CREATE INDEX IF NOT EXISTS index_returns_createdAt ON returns (createdAt)',
  'CREATE INDEX IF NOT EXISTS index_expenses_createdAt ON expenses (createdAt)',
  'CREATE INDEX IF NOT EXISTS index_audit_createdAt ON audit (createdAt)',
  'CREATE INDEX IF NOT EXISTS index_stock_movements_createdAt ON stock_movements (createdAt)',
];
