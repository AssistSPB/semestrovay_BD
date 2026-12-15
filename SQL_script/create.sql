
BEGIN;

-- Отделы
CREATE TABLE departments (
    department_id SERIAL PRIMARY KEY,
    department_name VARCHAR(100) NOT NULL UNIQUE,
    head_employee_id INTEGER
);

-- Сотрудники
CREATE TABLE employees (
    employee_id SERIAL PRIMARY KEY,
    full_name VARCHAR(150) NOT NULL,
    birth_date DATE NOT NULL,
    hire_date DATE NOT NULL,
    category VARCHAR(50) NOT NULL,
    department_id INTEGER NOT NULL,

    CONSTRAINT fk_employee_department
        FOREIGN KEY (department_id)
        REFERENCES departments(department_id),

    CONSTRAINT uq_employee_department
        UNIQUE (department_id, employee_id),

    CONSTRAINT chk_employee_category
        CHECK (category IN (
            'Конструктор',
            'Инженер',
            'Техник',
            'Лаборант',
            'Обслуживающий персонал'
        )),

    CONSTRAINT chk_employee_dates
        CHECK (hire_date >= birth_date)
);

-- Начальник отдела должен работать в этом отделе
ALTER TABLE departments
ADD CONSTRAINT fk_department_head
FOREIGN KEY (department_id, head_employee_id)
REFERENCES employees(department_id, employee_id);

-- Организации: заказчики и субподрядчики
CREATE TABLE organizations (
    organization_id SERIAL PRIMARY KEY,
    organization_name VARCHAR(150) NOT NULL,
    organization_type VARCHAR(20) NOT NULL,
    address VARCHAR(200),
    phone VARCHAR(30),

    CONSTRAINT chk_organization_type
        CHECK (organization_type IN ('customer', 'subcontractor')),

    CONSTRAINT uq_organization_type
        UNIQUE (organization_id, organization_type)
);

-- Договоры
CREATE TABLE contracts (
    contract_id SERIAL PRIMARY KEY,
    contract_number VARCHAR(50) NOT NULL UNIQUE,
    customer_id INTEGER NOT NULL,
    customer_type VARCHAR(20) NOT NULL DEFAULT 'customer',
    manager_id INTEGER NOT NULL,
    contract_date DATE NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE,
    status VARCHAR(30) NOT NULL,

    CONSTRAINT fk_contract_customer
        FOREIGN KEY (customer_id, customer_type)
        REFERENCES organizations(organization_id, organization_type),

    CONSTRAINT fk_contract_manager
        FOREIGN KEY (manager_id)
        REFERENCES employees(employee_id),

    CONSTRAINT chk_contract_customer_type
        CHECK (customer_type = 'customer'),

    CONSTRAINT chk_contract_dates
        CHECK (end_date IS NULL OR end_date >= start_date),

    CONSTRAINT chk_contract_status
        CHECK (status IN ('Планируется', 'В работе', 'Завершен'))
);

-- Проекты
CREATE TABLE projects (
    project_id SERIAL PRIMARY KEY,
    project_name VARCHAR(150) NOT NULL,
    manager_id INTEGER NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE,
    status VARCHAR(30) NOT NULL,

    CONSTRAINT fk_project_manager
        FOREIGN KEY (manager_id)
        REFERENCES employees(employee_id),

    CONSTRAINT chk_project_dates
        CHECK (end_date IS NULL OR end_date >= start_date),

    CONSTRAINT chk_project_status
        CHECK (status IN ('Планируется', 'В работе', 'Завершен'))
);

-- Связь договоров и проектов
CREATE TABLE contract_projects (
    contract_id INTEGER NOT NULL,
    project_id INTEGER NOT NULL,

    PRIMARY KEY (contract_id, project_id),

    CONSTRAINT fk_cp_contract
        FOREIGN KEY (contract_id)
        REFERENCES contracts(contract_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_cp_project
        FOREIGN KEY (project_id)
        REFERENCES projects(project_id)
        ON DELETE CASCADE
);

-- Участие сотрудников в договорах и проектах
CREATE TABLE employee_assignments (
    assignment_id SERIAL PRIMARY KEY,
    employee_id INTEGER NOT NULL,
    contract_id INTEGER,
    project_id INTEGER,
    role VARCHAR(100) NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE,

    CONSTRAINT fk_assignment_employee
        FOREIGN KEY (employee_id)
        REFERENCES employees(employee_id),

    CONSTRAINT fk_assignment_contract
        FOREIGN KEY (contract_id)
        REFERENCES contracts(contract_id),

    CONSTRAINT fk_assignment_project
        FOREIGN KEY (project_id)
        REFERENCES projects(project_id),

    CONSTRAINT chk_assignment_target
        CHECK (
            (contract_id IS NOT NULL AND project_id IS NULL)
            OR
            (contract_id IS NULL AND project_id IS NOT NULL)
        ),

    CONSTRAINT chk_assignment_dates
        CHECK (end_date IS NULL OR end_date >= start_date)
);

-- Оборудование
CREATE TABLE equipment (
    equipment_id SERIAL PRIMARY KEY,
    equipment_name VARCHAR(150) NOT NULL,
    inventory_number VARCHAR(50) NOT NULL UNIQUE,
    ownership_type VARCHAR(20) NOT NULL,
    owner_department_id INTEGER,

    CONSTRAINT fk_equipment_department
        FOREIGN KEY (owner_department_id)
        REFERENCES departments(department_id),

    CONSTRAINT chk_equipment_ownership
        CHECK (
            (ownership_type = 'department'
                AND owner_department_id IS NOT NULL)
            OR
            (ownership_type = 'organization'
                AND owner_department_id IS NULL)
        )
);

-- Передача оборудования отделам и проектам
CREATE TABLE equipment_assignments (
    assignment_id SERIAL PRIMARY KEY,
    equipment_id INTEGER NOT NULL,
    department_id INTEGER,
    project_id INTEGER,
    start_date DATE NOT NULL,
    end_date DATE,

    CONSTRAINT fk_equipment_assignment_equipment
        FOREIGN KEY (equipment_id)
        REFERENCES equipment(equipment_id),

    CONSTRAINT fk_equipment_assignment_department
        FOREIGN KEY (department_id)
        REFERENCES departments(department_id),

    CONSTRAINT fk_equipment_assignment_project
        FOREIGN KEY (project_id)
        REFERENCES projects(project_id),

    CONSTRAINT chk_equipment_assignment_target
        CHECK (
            (department_id IS NOT NULL AND project_id IS NULL)
            OR
            (department_id IS NULL AND project_id IS NOT NULL)
        ),

    CONSTRAINT chk_equipment_assignment_dates
        CHECK (end_date IS NULL OR end_date >= start_date)
);

-- Проверка занятости оборудования
CREATE OR REPLACE FUNCTION check_equipment_overlap()
RETURNS TRIGGER AS $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM equipment_assignments ea
        WHERE ea.equipment_id = NEW.equipment_id
          AND ea.assignment_id <> COALESCE(NEW.assignment_id, -1)
          AND daterange(
                ea.start_date,
                COALESCE(ea.end_date, 'infinity'::date),
                '[)'
              )
              &&
              daterange(
                NEW.start_date,
                COALESCE(NEW.end_date, 'infinity'::date),
                '[)'
              )
    ) THEN
        RAISE EXCEPTION
            'Оборудование уже занято в указанный период';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_check_equipment_overlap
BEFORE INSERT OR UPDATE ON equipment_assignments
FOR EACH ROW
EXECUTE FUNCTION check_equipment_overlap();

-- Выполненные работы
CREATE TABLE works (
    work_id SERIAL PRIMARY KEY,
    contract_id INTEGER NOT NULL,
    project_id INTEGER NOT NULL,
    subcontractor_id INTEGER,
    subcontractor_type VARCHAR(20) NOT NULL DEFAULT 'subcontractor',
    work_description TEXT NOT NULL,
    work_date DATE NOT NULL,
    cost NUMERIC(12,2) NOT NULL,
    labor_hours NUMERIC(10,2) NOT NULL,

    CONSTRAINT fk_work_contract_project
        FOREIGN KEY (contract_id, project_id)
        REFERENCES contract_projects(contract_id, project_id),

    CONSTRAINT fk_work_subcontractor
        FOREIGN KEY (subcontractor_id, subcontractor_type)
        REFERENCES organizations(organization_id, organization_type),

    CONSTRAINT chk_work_subcontractor_type
        CHECK (subcontractor_type = 'subcontractor'),

    CONSTRAINT chk_work_cost
        CHECK (cost >= 0),

    CONSTRAINT chk_work_labor
        CHECK (labor_hours >= 0)
);

-- Индексы
CREATE INDEX idx_employees_department
    ON employees(department_id);

CREATE INDEX idx_employees_category
    ON employees(category);

CREATE INDEX idx_contracts_customer
    ON contracts(customer_id);

CREATE INDEX idx_projects_manager
    ON projects(manager_id);

CREATE INDEX idx_assignments_employee
    ON employee_assignments(employee_id);

CREATE INDEX idx_equipment_assignments_equipment
    ON equipment_assignments(equipment_id);

CREATE INDEX idx_works_date
    ON works(work_date);

CREATE INDEX idx_works_project
    ON works(project_id);

CREATE INDEX idx_works_contract
    ON works(contract_id);

COMMIT;
