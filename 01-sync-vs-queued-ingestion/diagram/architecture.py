# /// script
# requires-python = ">=3.11"
# dependencies = ["diagrams==0.25.1"]
# ///
"""Render architecture.png. Run with: make diagram"""
from diagrams import Cluster, Diagram, Edge
from diagrams.aws.compute import EC2, Lambda
from diagrams.aws.database import Dynamodb
from diagrams.aws.integration import SQS
from diagrams.aws.network import APIGateway

GRAPH = {"fontsize": "20", "pad": "0.4", "nodesep": "0.7", "ranksep": "1.1"}

with Diagram(
    "Synchronous vs. queued ingestion",
    filename="architecture",
    outformat="png",
    show=False,
    direction="LR",
    graph_attr=GRAPH,
):
    client = EC2("k6 load generator\n10 > 100 > 10 req/s")
    api = APIGateway("HTTP API")
    client >> api

    with Cluster("Direct: 200 means stored"):
        writer = Lambda("Writer")
        direct_table = Dynamodb("Table\n25 writes/s")
        api >> Edge(label="POST /direct") >> writer >> direct_table

    with Cluster("Queued: 200 means accepted"):
        queue = SQS("Ingest queue")
        consumer = Lambda("Paced consumer\n2 x 12 writes/s")
        queued_table = Dynamodb("Table\n25 writes/s")
        dlq = SQS("Dead-letter queue")
        api >> Edge(label="POST /queued") >> queue >> consumer >> queued_table
        queue >> Edge(label="after 5 receives", style="dashed") >> dlq
