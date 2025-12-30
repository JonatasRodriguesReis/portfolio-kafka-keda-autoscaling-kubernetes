import json
import time
from confluent_kafka import Producer

import os
bootstrap = os.getenv("BOOTSTRAP_SERVERS", "localhost:9092")
print("BOOTSTRAP_SERVERS =", bootstrap)


conf = {
    "bootstrap.servers": bootstrap
}

print("Kafka producer started")

producer = Producer(conf)

def delivery_report(err, msg):
    if err:
        print(f"Delivery failed: {err}")
    else:
        print(f"Produced to {msg.topic()} in partition [{msg.partition()}]")

i = 0
while True:
    # Burst size (increase to overload)
    for _ in range(20):
        event = {
            "event_id": i,
            "type": "payment",
            "amount": i * 10
        }

        producer.produce(
            "events",
            value=json.dumps(event).encode("utf-8"),
            callback=delivery_report
        )
        i += 1

    producer.poll(0)

    # Short pause between bursts
    time.sleep(0.5)
