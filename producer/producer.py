import os
import time
import json
from confluent_kafka import Producer

bootstrap = os.getenv("BOOTSTRAP_SERVERS")
topic = os.getenv("TOPIC", "events")
rate = int(os.getenv("PRODUCE_RATE_MS", "10"))
run_seconds = int(os.getenv("RUN_SECONDS", "300"))
batch_size = int(os.getenv("BATCH_SIZE", "10"))
log_every = int(os.getenv("LOG_EVERY", "1000"))

producer = Producer({
    "bootstrap.servers": bootstrap,
    "linger.ms": 5,
    "queue.buffering.max.messages": 200000
})

start = time.time()
sent = 0

while time.time() - start < run_seconds:
    for _ in range(batch_size):
        event = {
            "event_id": sent,
            "type": "payment",
            "amount": sent * 10
        }
        producer.produce(topic, json.dumps(event))
        sent += 1

        if sent % log_every == 0:
            print(f"Produced {sent} events")

    producer.poll(0)
    time.sleep(rate / 1000)

producer.flush()
print(f"Finished producing {sent} events")
