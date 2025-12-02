"""
Kafka consumer for the RevenueGuard ML anomaly detection service.

Consumes billing events from billing.events.v1 and publishes anomaly
alerts to anomaly.alerts.v1 using the ZScoreDetector.

Can run as:
  - A long-running process (ECS task)
  - A Lambda function triggered by EventBridge (batch mode)
"""

import json
import logging
import os
import signal
import sys
from typing import Optional

import redis
from confluent_kafka import Consumer, Producer, KafkaError, KafkaException

from ml.detectors.zscore_detector import ZScoreDetector

logging.basicConfig(
    level=os.environ.get("LOG_LEVEL", "INFO"),
    format="%(asctime)s [%(name)s] %(levelname)s %(message)s",
)
logger = logging.getLogger(__name__)


def create_redis_client() -> redis.Redis:
    return redis.Redis.from_url(
        os.environ.get("REDIS_URL", "redis://localhost:6379/0"),
        decode_responses=True,
        socket_connect_timeout=5,
        socket_timeout=5,
    )


def create_consumer() -> Consumer:
    return Consumer(
        {
            "bootstrap.servers": os.environ.get("KAFKA_BROKERS", "localhost:9092"),
            "group.id": os.environ.get("KAFKA_CONSUMER_GROUP_ANOMALY", "anomaly-detector"),
            "auto.offset.reset": "earliest",
            "enable.auto.commit": False,
            "max.poll.interval.ms": 300_000,
            "session.timeout.ms": 30_000,
            "security.protocol": os.environ.get("KAFKA_SECURITY_PROTOCOL", "PLAINTEXT"),
        }
    )


def create_producer() -> Producer:
    return Producer(
        {
            "bootstrap.servers": os.environ.get("KAFKA_BROKERS", "localhost:9092"),
            "security.protocol": os.environ.get("KAFKA_SECURITY_PROTOCOL", "PLAINTEXT"),
            "acks": "all",
            "retries": 3,
            "linger.ms": 5,
        }
    )


def delivery_callback(err, msg):
    if err:
        logger.error(f"Message delivery failed: {err}")
    else:
        logger.debug(f"Alert delivered to {msg.topic()} partition {msg.partition()}")


class AnomalyDetectionConsumer:
    def __init__(self):
        self.redis_client = create_redis_client()
        self.consumer = create_consumer()
        self.producer = create_producer()
        self.detector = ZScoreDetector(
            redis_client=self.redis_client,
            threshold=float(os.environ.get("ANOMALY_THRESHOLD_ZSCORE", "2.5")),
            min_samples=int(os.environ.get("ANOMALY_MIN_SAMPLES", "10")),
            window_size=int(os.environ.get("ANOMALY_BASELINE_WINDOW_DAYS", "30")),
        )
        self.running = False
        self.input_topic = os.environ.get("KAFKA_TOPIC_BILLING_EVENTS", "billing.events.v1")
        self.output_topic = os.environ.get("KAFKA_TOPIC_ANOMALY_ALERTS", "anomaly.alerts.v1")

    def run(self, max_messages: Optional[int] = None) -> None:
        """Start consuming. max_messages is used for Lambda/batch mode."""
        self.consumer.subscribe([self.input_topic])
        self.running = True

        # Graceful shutdown on SIGTERM / SIGINT
        signal.signal(signal.SIGTERM, self._shutdown)
        signal.signal(signal.SIGINT, self._shutdown)

        logger.info(f"Starting anomaly detection consumer on topic={self.input_topic}")
        messages_processed = 0

        try:
            while self.running:
                msg = self.consumer.poll(timeout=1.0)

                if msg is None:
                    if max_messages is not None:
                        break  # Batch mode: no more messages
                    continue

                if msg.error():
                    if msg.error().code() == KafkaError._PARTITION_EOF:
                        logger.debug(f"Reached end of partition {msg.partition()}")
                        if max_messages is not None:
                            break
                        continue
                    raise KafkaException(msg.error())

                self._process_message(msg)
                self.consumer.commit(asynchronous=False)
                messages_processed += 1

                if max_messages and messages_processed >= max_messages:
                    logger.info(f"Reached max_messages limit ({max_messages}), stopping.")
                    break

        finally:
            self.consumer.close()
            self.producer.flush(timeout=10)
            logger.info(f"Consumer stopped. Processed {messages_processed} messages.")

    def _process_message(self, msg) -> None:
        try:
            event = json.loads(msg.value().decode("utf-8"))
        except json.JSONDecodeError as e:
            logger.error(f"Failed to decode message: {e}")
            return

        try:
            anomaly = self.detector.process_event(event)
        except Exception as e:
            logger.error(f"Detector error for event {event.get('external_event_id')}: {e}")
            return

        if anomaly:
            self._publish_anomaly(anomaly, event)

    def _publish_anomaly(self, anomaly: dict, original_event: dict) -> None:
        org_id = str(anomaly["organization_id"])

        self.producer.produce(
            topic=self.output_topic,
            key=org_id.encode("utf-8"),
            value=json.dumps(anomaly).encode("utf-8"),
            callback=delivery_callback,
        )
        self.producer.poll(0)  # Trigger callbacks without blocking

    def _shutdown(self, signum, frame):
        logger.info("Received shutdown signal, stopping consumer...")
        self.running = False


# Lambda entrypoint for batch mode
def lambda_handler(event, context):
    """AWS Lambda entrypoint. Processes up to 1000 messages per invocation."""
    consumer = AnomalyDetectionConsumer()
    consumer.run(max_messages=int(os.environ.get("LAMBDA_MAX_MESSAGES", "1000")))
    return {"statusCode": 200, "body": "Anomaly detection batch complete"}


if __name__ == "__main__":
    consumer = AnomalyDetectionConsumer()
    consumer.run()
