CREATE TABLE IF NOT EXISTS services (
    id SERIAL PRIMARY KEY,
    name TEXT NOT NULL,
    price INTEGER NOT NULL
);

INSERT INTO services (name, price)
SELECT 'AC Foam-Jet Service', 599
WHERE NOT EXISTS (SELECT 1 FROM services WHERE name = 'AC Foam-Jet Service');

INSERT INTO services (name, price)
SELECT 'Bathroom Deep Cleaning', 449
WHERE NOT EXISTS (SELECT 1 FROM services WHERE name = 'Bathroom Deep Cleaning');
