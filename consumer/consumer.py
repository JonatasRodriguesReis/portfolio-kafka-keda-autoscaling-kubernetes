import json
import time
import os
from confluent_kafka import Consumer, KafkaError

BOOTSTRAP_SERVERS = os.getenv("BOOTSTRAP_SERVERS", "kafka:29092")
TOPIC = os.getenv("TOPIC", "events")
GROUP_ID = os.getenv("GROUP_ID", "keda-consumer-group")

conf = {
    "bootstrap.servers": BOOTSTRAP_SERVERS,
    "group.id": GROUP_ID,
    "auto.offset.reset": "earliest",

    # Important for KEDA lag visibility
    "enable.auto.commit": True,

    # Stability
    "session.timeout.ms": 10000,
}

consumer = Consumer(conf)

consumer.subscribe([TOPIC])

print("Kafka consumer started")
print(f"Topic={TOPIC}, Group={GROUP_ID}")

try:
    while True:
        msg = consumer.poll(timeout=1.0)

        if msg is None:
            continue

        if msg.error():
            if msg.error().code() == KafkaError._PARTITION_EOF:
                continue
            else:
                print(f"Consumer error: {msg.error()}")
                continue

        event = json.loads(msg.value().decode("utf-8"))
        print(f"Consumed: {event}")

        # Simulate processing time (creates lag)
        print("Sleeping for 5 seconds to simulate processing delay...")
        time.sleep(5)

except KeyboardInterrupt:
    print("Shutting down consumer")

finally:
    consumer.close()
