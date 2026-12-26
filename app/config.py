"""Configuration — reads from .env via python-dotenv."""
import os
from dotenv import load_dotenv

load_dotenv()


class Config:
    SECRET_KEY     = os.getenv('SECRET_KEY', 'dev-secret-change-me')
    MYSQL_HOST     = os.getenv('MYSQL_HOST', 'localhost')
    MYSQL_PORT     = int(os.getenv('MYSQL_PORT', 3306))
    MYSQL_USER     = os.getenv('MYSQL_USER', 'root')
    MYSQL_PASSWORD = os.getenv('MYSQL_PASSWORD', '')
    MYSQL_DATABASE = os.getenv('MYSQL_DATABASE', 'orbital_debris_db')
    # Fixed reference date: keeps sample "upcoming" events in the future.
    AS_OF_DATE     = os.getenv('AS_OF_DATE', '2026-11-12')
