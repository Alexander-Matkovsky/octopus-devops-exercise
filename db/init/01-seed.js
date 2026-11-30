// Runs once, on the first start of an empty MongoDB volume (docker-entrypoint-initdb.d).
const dbName = process.env.MONGO_DB || 'fruitstore';
const target = db.getSiblingDB(dbName);

// Least-privilege user for the app: read/write on this database only.
target.createUser({
  user: process.env.MONGO_APP_USER,
  pwd: process.env.MONGO_APP_PASSWORD,
  roles: [{ role: 'readWrite', db: dbName }],
});

target.fruits.insertMany([
  { _id: 1, name: 'apples', qty: 5, rating: 3 },
  { _id: 2, name: 'bananas', qty: 7, rating: 1, microsieverts: 0.1 },
  { _id: 3, name: 'oranges', qty: 6, rating: 2 },
  { _id: 4, name: 'avocados', qty: 3, rating: 5 },
]);
target.fruits.createIndex({ name: 1 }, { unique: true });
print(`seeded ${target.fruits.countDocuments()} fruits into ${dbName}`);
