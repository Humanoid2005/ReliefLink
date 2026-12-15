"""Email the configured Gmail account after a successful ReliefLink deployment."""

import os
import smtplib
import ssl
from email.message import EmailMessage


def main():
    address = os.environ["SMTP_USER"]
    build = os.environ["BUILD_NUMBER"]

    message = EmailMessage()
    message["From"] = address
    message["To"] = address
    message["Subject"] = f"ReliefLink build {build} deployed successfully"
    message.set_content(
        f"ReliefLink build {build} is running in Minikube.\n\n"
        "App on the Jenkins Mac: http://localhost:8088\n"
        f"Jenkins build: {os.environ['BUILD_URL']}\n"
    )

    with smtplib.SMTP_SSL("smtp.gmail.com", 465, context=ssl.create_default_context(), timeout=20) as smtp:
        smtp.login(address, os.environ["SMTP_PASSWORD"])
        smtp.send_message(message)


if __name__ == "__main__":
    main()
