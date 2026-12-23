-- Computer Inventory & Asset Management System
-- Smart Technology Limited (DIT1102 Project 1)
-- Run ONCE in a new Supabase project: SQL Editor > New query > paste > Run

begin;

create table departments (
  id   int generated always as identity primary key,
  name text not null unique
);

create table staff (
  id            int generated always as identity primary key,
  full_name     text not null,
  email         text not null unique,
  department_id int not null references departments(id)
);

create table categories (
  id   int generated always as identity primary key,
  name text not null unique
);

create table assets (
  id              int generated always as identity primary key,
  asset_tag       text not null unique,
  name            text not null,
  category_id     int not null references categories(id),
  serial_number   text not null unique,
  purchase_date   date not null,
  warranty_expiry date,
  status          text not null default 'Available'
    check (status in ('Available','Assigned','Under Maintenance','Retired'))
);

create table assignments (
  id            int generated always as identity primary key,
  asset_id      int not null references assets(id),
  staff_id      int references staff(id),
  department_id int references departments(id),
  assigned_date date not null default current_date,
  returned_date date,
  -- either a person or a department, never both
  check (num_nonnulls(staff_id, department_id) = 1),
  check (returned_date >= assigned_date)
);

create table maintenance (
  id             int generated always as identity primary key,
  asset_id       int not null references assets(id),
  description    text not null,
  due_date       date not null,
  started_date   date,
  completed_date date,
  cost           numeric(12,2) check (cost >= 0),
  check (completed_date >= started_date)
);

-- Works out an asset's status from its open records
create function refresh_asset_status(p_asset int) returns void
language sql as $$
  update assets set status = case
    when exists (select 1 from maintenance where asset_id = p_asset
                 and started_date is not null and completed_date is null)
      then 'Under Maintenance'
    when exists (select 1 from assignments where asset_id = p_asset
                 and returned_date is null)
      then 'Assigned'
    else 'Available'
  end
  where id = p_asset and status <> 'Retired';
$$;

create function check_assignment() returns trigger
language plpgsql as $$
begin
  if new.returned_date is null and
     (select status from assets where id = new.asset_id for update) <> 'Available' then
    raise exception 'Only an Available asset can be assigned';
  end if;
  return new;
end $$;

create function check_maintenance() returns trigger
language plpgsql as $$
begin
  if new.completed_date is null and
     (select status from assets where id = new.asset_id) = 'Retired' then
    raise exception 'A retired asset cannot be maintained';
  end if;
  return new;
end $$;

create function sync_status() returns trigger
language plpgsql as $$
begin
  perform refresh_asset_status(new.asset_id);
  return new;
end $$;

create function check_retire() returns trigger
language plpgsql as $$
begin
  if new.status = 'Retired' and exists (
       select 1 from assignments where asset_id = new.id and returned_date is null) then
    raise exception 'Return the asset before retiring it';
  end if;
  return new;
end $$;

create trigger assignment_check before insert on assignments
  for each row execute function check_assignment();
create trigger assignment_sync after insert or update on assignments
  for each row execute function sync_status();
create trigger maintenance_check before insert on maintenance
  for each row execute function check_maintenance();
create trigger maintenance_sync after insert or update on maintenance
  for each row execute function sync_status();
create trigger retire_check before update of status on assets
  for each row execute function check_retire();

-- Security: only logged-in users can read or change data
do $$
declare t text;
begin
  foreach t in array array['departments','staff','categories','assets','assignments','maintenance'] loop
    execute format('alter table %I enable row level security', t);
    execute format('create policy admin_read on %I for select to authenticated using (true)', t);
    execute format('create policy admin_add on %I for insert to authenticated with check (true)', t);
    execute format('create policy admin_edit on %I for update to authenticated using (true) with check (true)', t);
    execute format('grant select, insert, update on %I to authenticated', t);
  end loop;
end $$;

-- SAMPLE DATA (fictional)
insert into departments (name) values
  ('ICT'), ('Finance'), ('Human Resources'), ('Sales'), ('Operations');

insert into staff (full_name, email, department_id) values
  ('Staff One',   'staff1@example.com', 1),
  ('Staff Two',   'staff2@example.com', 2),
  ('Staff Three', 'staff3@example.com', 3),
  ('Staff Four',  'staff4@example.com', 4),
  ('Staff Five',  'staff5@example.com', 5);

insert into categories (name) values
  ('Desktop'), ('Laptop'), ('Printer'), ('Network Device'), ('Server'), ('Monitor');

insert into assets (asset_tag, name, category_id, serial_number, purchase_date, warranty_expiry) values
  ('STL-001','Dell OptiPlex 7010',1,'SN-DT-001','2024-01-15','2027-01-15'),
  ('STL-002','HP ProDesk 400',1,'SN-DT-002','2024-03-10','2027-03-10'),
  ('STL-003','Lenovo ThinkCentre M70',1,'SN-DT-003','2025-02-01','2028-02-01'),
  ('STL-004','Dell OptiPlex 3000',1,'SN-DT-004','2023-06-20','2026-06-20'),
  ('STL-005','HP EliteBook 840',2,'SN-LT-005','2025-01-12','2028-01-12'),
  ('STL-006','Dell Latitude 5440',2,'SN-LT-006','2025-04-18','2028-04-18'),
  ('STL-007','Lenovo ThinkPad E14',2,'SN-LT-007','2024-12-20','2026-12-20'),
  ('STL-008','HP ProBook 450',2,'SN-LT-008','2024-08-05','2027-08-05'),
  ('STL-009','Acer TravelMate P2',2,'SN-LT-009','2023-09-14','2025-09-14'),
  ('STL-010','HP LaserJet Pro M404',3,'SN-PR-010','2024-05-22','2027-05-22'),
  ('STL-011','Canon imageCLASS MF445',3,'SN-PR-011','2025-07-01','2027-07-01'),
  ('STL-012','Epson EcoTank L3250',3,'SN-PR-012','2022-11-11','2024-11-11'),
  ('STL-013','Cisco Catalyst 2960 Switch',4,'SN-NW-013','2023-02-27','2028-02-27'),
  ('STL-014','MikroTik hEX Router',4,'SN-NW-014','2024-10-09','2026-12-30'),
  ('STL-015','Ubiquiti UniFi Access Point',4,'SN-NW-015','2025-03-16','2027-03-16'),
  ('STL-016','TP-Link 24-Port Switch',4,'SN-NW-016','2025-05-30','2028-05-30'),
  ('STL-017','Dell PowerEdge T150',5,'SN-SV-017','2024-02-14','2029-02-14'),
  ('STL-018','HPE ProLiant ML30',5,'SN-SV-018','2023-12-01','2026-12-31'),
  ('STL-019','Dell P2422H Monitor',6,'SN-MN-019','2025-08-23','2028-08-23'),
  ('STL-020','Samsung 24-inch Monitor',6,'SN-MN-020','2022-04-04','2025-04-04');

insert into assignments (asset_id, staff_id, department_id, assigned_date) values
  (1,1,null,'2026-09-07'), (2,2,null,'2026-09-08'), (5,3,null,'2026-09-14'),
  (6,4,null,'2026-10-01'), (8,5,null,'2026-10-12'), (10,null,2,'2026-09-21'),
  (13,null,1,'2026-09-02'), (19,1,null,'2026-11-02');

insert into maintenance (asset_id, description, due_date, started_date, completed_date, cost) values
  (1,'Clean and update operating system','2026-10-05','2026-10-05','2026-10-05',150),
  (10,'Replace toner and clean rollers','2026-10-20','2026-10-21','2026-10-22',600),
  (17,'Server health check and backup test','2026-11-10','2026-11-10','2026-11-11',900),
  (9,'Replace faulty battery','2026-11-30','2026-12-01',null,null),
  (4,'Hard disk diagnostics','2026-12-03','2026-12-07',null,null),
  (14,'Router firmware update','2026-12-18',null,null,null);

update assets set status = 'Retired' where asset_tag in ('STL-012','STL-020');

commit;
