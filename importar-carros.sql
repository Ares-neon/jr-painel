-- Estoque da JR importado do site (29 veículos).
-- Câmbio e combustível só foram preenchidos onde o nome do carro dizia
-- explicitamente (MT, CVT, Aut., Diesel, Flex). O resto ficou em branco.

alter table veiculos add column if not exists versao text;
alter table veiculos add column if not exists carroceria text;
alter table veiculos add column if not exists descricao text;

insert into veiculos
  (marca, modelo, versao, ano_fab, ano_modelo, km, preco, cambio, combustivel, carroceria, fotos, descricao)
values
  ('Caoa Chery', 'Tiggo 5X', 'TXS', 2021, 2022, 76231, 97900, null, null, 'SUV', '{}', null),
  ('Chevrolet', 'Camaro', '50th', 2016, 2017, 56620, 379900, null, null, 'Cupê', '{}', null),
  ('Chevrolet', 'Tracker', '1.2T Premier', 2020, 2021, 89890, 99900, null, null, 'SUV', '{}', null),
  ('Chevrolet', 'Onix Plus', '1.0 Turbo LTZ', 2024, 2025, 43307, 91900, null, null, 'Sedan', '{}', null),
  ('Chevrolet', 'Onix', '1.0 MT LT', 2019, 2019, 115903, 58900, 'Manual', null, 'Hatch', '{}', null),
  ('Chevrolet', 'Onix', 'Joy', 2020, 2020, 90472, 59900, null, null, 'Hatch', '{}', null),
  ('Chevrolet', 'Onix', '1.0 MT LT2', 2024, 2025, 45623, 73900, 'Manual', null, 'Hatch', '{}', null),
  ('Chevrolet', 'Onix', '1.0 MT LT2', 2024, 2025, 45623, 73900, 'Manual', null, 'Hatch', '{}', null),
  ('Chevrolet', 'Spin', '1.8 LT Advantage', 2014, 2015, 169449, 55900, null, null, 'Minivan', '{}', null),
  ('Fiat', 'Mobi', 'Like', 2022, 2023, 58710, 58900, null, null, 'Hatch', '{}', null),
  ('Fiat', 'Bravo', 'Essence Dualogic', 2012, 2013, 92427, 38900, 'Automático', null, 'Hatch', '{}', null),
  ('Fiat', 'Argo', 'Drive 1.0', 2024, 2025, 45588, 75900, null, null, 'Hatch', '{}', null),
  ('Fiat', 'Strada', 'Freedom 1.3 CS', 2021, 2021, 66231, 76900, null, null, 'Picape', '{}', null),
  ('Ford', 'F-250', 'XLT L', 1999, 1900, 120334, 219900, null, null, 'Picape', '{}', null),
  ('Ford', 'Ka', 'SE 1.0', 2019, 2019, 80030, 51900, null, null, 'Hatch', '{}', null),
  ('Ford', 'EcoSport', 'FSL 1.5', 2019, 2020, 39667, 75900, null, null, 'SUV', '{}', null),
  ('Hyundai', 'Tucson', 'Turbo GLS', 2021, 2022, 50900, 132900, null, null, 'SUV', '{}', null),
  ('Hyundai', 'Creta', '1.0 Turbo N Line', 2023, 2024, 37966, 144900, null, null, 'SUV', '{}', null),
  ('Hyundai', 'HB20S', '1.0 Comfort', 2024, 2025, 39667, 80900, null, null, 'Sedan', '{}', null),
  ('Honda', 'CR-V', 'LX Flex', 2014, 2014, 125711, 83900, null, 'Flex', 'SUV', '{}', null),
  ('Jeep', 'Compass', 'Série S', 2023, 2023, 30690, 159900, null, null, 'SUV', '{}', null),
  ('Mitsubishi', 'Outlander', '2.2 Diesel', 2015, 2016, 114467, 119900, null, 'Diesel', 'SUV', array['https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-1.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-2.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-3.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-4.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-5.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-6.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-7.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-8.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-9.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-10.jpg','https://ares-neon.github.io/jr-veiculos/assets/fotos/outlander/outlander-11.jpg'], 'O Mitsubishi Outlander 2.2 Diesel AWD 2015/2016 é um SUV completo e sofisticado, com motor 2.2 turbo diesel de alto rendimento e tração 4×4 inteligente. Conta com 7 lugares, bancos em couro, teto solar, multimídia com tela touch, ar-condicionado automático dual-zone, rodas de liga leve aro 18 e luzes DRL. Câmbio automático e apenas 114.467 km rodados. Revisado, com procedência garantida e pronto para transferência.'),
  ('Mitsubishi', 'ASX', '2.0 CVT', 2013, 2014, 81781, 71900, 'Automático', null, 'SUV', '{}', null),
  ('Renault', 'Sandero', '1.0 16V Aut.', 2012, 2013, 122334, 35900, 'Automático', null, 'Hatch', '{}', null),
  ('Volkswagen', 'Saveiro', 'Robust CD', 2020, 2021, 85363, 66900, null, null, 'Picape', '{}', null),
  ('Volkswagen', 'Saveiro', 'Robust CD', 2021, 2022, 70798, 66900, null, null, 'Picape', '{}', null),
  ('Volkswagen', 'Gol', '1.6 MSI', 2020, 2021, 59105, 59900, null, null, 'Hatch', '{}', null),
  ('Volkswagen', 'SpaceFox', 'Sport', 2010, 2011, 113886, 44900, null, null, 'Minivan', '{}', null),
  ('Volkswagen', 'T-Cross', '1.0 TSI', 2024, 2025, 44313, 120900, null, null, 'SUV', '{}', null);
