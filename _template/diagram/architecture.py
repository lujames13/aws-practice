# /// script
# requires-python = ">=3.11"
# dependencies = ["diagrams==0.25.1"]
# ///
"""Render architecture.png. Run with: make diagram"""
from diagrams import Diagram
from diagrams.aws.compute import Lambda
from diagrams.aws.general import User

with Diagram("Lab title", filename="architecture", outformat="png", show=False):
    User("Client") >> Lambda("Replace me")
