# ASTRA – Advanced Space Tracking and Risk Assessment

A database-driven web application for managing orbital objects, monitoring close-approach events, assessing collision risks, planning avoidance manoeuvres, and tracking space debris removal missions.

**ASTRA** is an academic DBMS project developed using Python, Flask, and MySQL. It simulates the workflow of a space surveillance system through a relational database and an interactive web interface.

> **Data Disclaimer:** All orbital data is simulated for academic demonstration. Risk scores and thresholds are project-defined and do not represent official aerospace safety standards.

## Key Features

- **Space Object Management:** Register and manage satellites, debris, rocket bodies, and inactive satellites.
- **Orbital Tracking:** Store orbital parameters and ground-station observations.
- **Collision Event Monitoring:** Record and manage predicted close-approach events between space objects.
- **Risk Assessment:** Calculate and classify collision risk using database-driven scoring logic.
- **Avoidance Manoeuvres:** Plan and track satellite manoeuvres to mitigate potential collisions.
- **Debris Removal Missions:** Manage proposed, approved, launched, and completed debris removal missions.
- **Operator Management:** Maintain information about satellite operators and their associated objects.
- **Analytics Dashboard:** View system statistics, collision events, risk distributions, and orbital visualisations.

## Technology Stack

| Layer | Technology |
|---|---|
| Programming Language | Python |
| Backend Framework | Flask |
| Database | MySQL 8.0+ |
| Database Connector | MySQL Connector/Python |
| Frontend | HTML, CSS, JavaScript |
| UI Framework | Bootstrap 5 |
| Charts | Chart.js |
| Templating | Jinja2 |
| Configuration | python-dotenv |

## Database Concepts Implemented

This project demonstrates practical implementation of:

- Relational database design and normalization
- Primary and foreign key constraints
- Entity relationships
- SQL joins and complex queries
- Views
- Stored procedures
- Database triggers
- Generated columns
- Transactions and row locking
- Referential integrity

## System Workflow

1. Register satellite operators.
2. Add and manage orbital objects.
3. Record orbital parameters and observations.
4. Register close-approach events.
5. Perform collision risk assessments.
6. Plan avoidance manoeuvres where required.
7. Manage debris removal missions.
8. Monitor system activities through the dashboard.

## Project Structure

```text
orbital-debris-management-system/
│
├── app/
│   ├── routes/
│   ├── templates/
│   ├── static/
│   ├── config.py
│   ├── db.py
│   └── __init__.py
│
├── Database/
│   ├── SQL schema
│   ├── Sample data
│   ├── Views
│   ├── Triggers
│   ├── Stored procedures
│   └── ER diagram
│
├── Project_Documentation/
├── requirements.txt
├── .env.example
├── .gitignore
├── run.py
└── README.md
```

## Installation and Setup

### Prerequisites

- Python 3.10 or above
- MySQL 8.0.16 or above
- Git

### 1. Clone the Repository

```bash
git clone https://github.com/YOUR-USERNAME/orbital-debris-management-system.git
cd orbital-debris-management-system
```

### 2. Create a Virtual Environment

```bash
python -m venv .venv
```

Activate it:

**Windows**
```bash
.venv\Scripts\activate
```

**macOS/Linux**
```bash
source .venv/bin/activate
```

### 3. Install Dependencies

```bash
pip install -r requirements.txt
```

### 4. Configure Environment Variables

Create your local `.env` file using the provided example:

```bash
copy .env.example .env
```

Configure your MySQL connection credentials and application secret key in `.env`.

### 5. Set Up the Database

Open MySQL and execute the SQL scripts provided in the `Database/` directory in their required dependency order.

The scripts include database creation, table definitions, sample data, views, triggers, stored procedures, and integration.

**Note:** The database reset script is destructive. Use it only when you intend to recreate the database.

### 6. Run the Application

```bash
python run.py
```

Open your browser:

`http://127.0.0.1:8080`

## Project Limitations

- Orbital information and collision events use simulated data.
- The orbital visualisation is illustrative, not real-time satellite tracking.
- Collision risk scores are project-defined indicators, not actual collision probabilities.
- The application is designed for local academic demonstration.

## Project Documentation

Detailed project documentation, database design, workflow, and viva preparation materials are available in the `Project_Documentation/` directory.

---

**ASTRA – Advanced Space Tracking and Risk Assessment**

*An academic DBMS project focused on relational database design and space debris management.*