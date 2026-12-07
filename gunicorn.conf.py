# Settings for running the app on a hosting website (Railway, Render, ...).
# Locally you still use:  python app.py
import os

bind = "0.0.0.0:" + os.environ.get("PORT", "3000")  # the hosting site tells us the port
workers = 1   # keep 1: logged-in sessions are stored in memory, so they must stay in one process
threads = 8   # but allow 8 requests at the same time


def on_starting(server):
    """Before the website starts, fill the database if it is empty (see setup_database.py)."""
    try:
        import setup_database
        setup_database.main()
    except Exception as error:  # the website still starts, and the error shows in the logs
        print("Database setup failed:", error)
