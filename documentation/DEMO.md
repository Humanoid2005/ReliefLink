# ReliefLink demo

Screenshots of ReliefLink running on Kubernetes (the cluster the Jenkins pipeline deploys), served
on `relieflink.local`, with Grafana and Prometheus on `grafana.relieflink.local` and
`prometheus.relieflink.local`.

The scenario is set in Mysuru. **Asha Rao** (a person in need, in Saraswathipuram) asks for
40 L of water. **Ravi Kumar** (a volunteer, in Jayalakshmipuram) picks it up from the
**Bengaluru Relief Trust**'s Kuvempunagar depot and delivers it. The organisation also checks a
family into its shelter at Kalamandira. Each handover is confirmed with a 6-digit code.

## Contents

1. [Signing in](#1-signing-in)
2. [Organisation](#2-organisation)
3. [Volunteer](#3-volunteer)
4. [Person in need](#4-person-in-need)
5. [Profiles](#5-profiles)
6. [Grafana](#6-grafana)
7. [Prometheus](#7-prometheus)

## 1. Signing in

**Choose a role:** the first screen asks whether you need help, want to volunteer or represent an organisation.

![Choose a role](assets/screenshots/01-choose-role.png)

**Volunteer registration:** a volunteer gives how much they can carry, their passenger seats and their address (search, current location or a pin on the map).

![Volunteer registration](assets/screenshots/02-register-volunteer.png)

**Log in:** email and password, with links to reset the password or create an account.

![Log in](assets/screenshots/03-login.png)

**Forgot password:** step 1 of resetting a password; a 6-digit code is emailed to the user.

![Forgot password](assets/screenshots/04-forgot-password.png)

## 2. Organisation

**Inventory:** the organisation's water, food, medicine, water tanker and shelter beds, with what is available and what is reserved for matched requests.

![Inventory](assets/screenshots/10-org-inventory.png)

**Add a resource:** the dialog for adding stock: its type, quantity and unit, whether it is fixed or mobile, and where it is.

![Add a resource](assets/screenshots/11-org-add-resource.png)

**Handover waiting:** Ravi has accepted the water task, so the depot waits for him to show his pickup code.

![Handover waiting](assets/screenshots/12-org-handover-waiting.png)

**Pickup code entered:** the depot types in the code Ravi shows on his phone.

![Pickup code entered](assets/screenshots/13-org-pickup-code-entered.png)

**Pickup confirmed:** the code matches, so the water moves to *Done*, marked as on the way.

![Pickup confirmed](assets/screenshots/13b-org-pickup-confirmed.png)

**Shelter check-in waiting:** a family is booked into 3 shelter beds; the shelter checks them in with the code from their app.

![Shelter check-in waiting](assets/screenshots/14-org-shelter-checkin-waiting.png)

**Guests and finished handovers:** the family is now a current guest, and both the check-in and the water pickup are done.

![Guests and finished handovers](assets/screenshots/15-org-handovers-guests-and-done.png)

**Inventory afterwards:** the delivered water and the booked beds have been taken off the stock, and new matches show as reserved.

![Inventory afterwards](assets/screenshots/16-org-inventory-after.png)

## 3. Volunteer

**On duty:** Ravi is on duty, sharing his location every minute, with his free capacity and seats; no tasks yet.

![On duty](assets/screenshots/20-volunteer-home-on-duty.png)

**Task offered:** a new task to carry 40 L of water, with the time left to answer before it goes to someone else.

![Task offered](assets/screenshots/21-volunteer-task-offered.png)

**Task detail:** the pickup and drop-off points on a map, with phone numbers, directions and the *Accept* and *Turn down* buttons.

![Task detail](assets/screenshots/22-volunteer-task-detail.png)

**Task accepted:** Ravi's pickup code, which he shows at the depot.

![Task accepted](assets/screenshots/23-volunteer-task-accepted.png)

**In transit:** the pickup is ticked off; on arrival, Ravi asks Asha for her delivery code.

![In transit](assets/screenshots/24-volunteer-in-transit.png)

**Delivery code entered:** Ravi types in the code from Asha's app to confirm the delivery.

![Delivery code entered](assets/screenshots/24b-volunteer-delivery-code-entered.png)

**Delivered:** the task is complete.

![Delivered](assets/screenshots/25-volunteer-delivered.png)

**New tasks:** two more offers (medicine and food) arrive; his free capacity now reflects the load he can still take.

![New tasks](assets/screenshots/26-volunteer-new-tasks.png)

**History:** Ravi's completed tasks.

![History](assets/screenshots/27-volunteer-history.png)

## 4. Person in need

**Request form:** Asha picks what she needs, how much, where she is and an optional note.

![Request form](assets/screenshots/30-user-request-form.png)

**Map picker:** she can drop a pin on the map instead of typing an address.

![Map picker](assets/screenshots/31-user-request-map-picker.png)

**Matched:** the nearest supply and volunteer are found; her delivery code is shown while she waits for the volunteer to accept.

![Matched](assets/screenshots/32-user-request-matched.png)

**Volunteer accepted:** Ravi's name and phone number appear, with his live position on the map.

![Volunteer accepted](assets/screenshots/33-user-volunteer-accepted-live.png)

**On the way:** the supplies are picked up and Ravi's position updates live as he drives.

![On the way](assets/screenshots/34-user-in-transit-live-map.png)

**Delivered:** the request is complete, with every step of the timeline ticked.

![Delivered](assets/screenshots/35-user-request-completed.png)

**My requests:** her active requests (food, medicine, shelter) and past ones (delivered and cancelled).

![My requests](assets/screenshots/36-user-my-requests.png)

**Medicine request:** a request for 20 paracetamol tablets, matched and waiting for a volunteer.

![Medicine request](assets/screenshots/37-user-medicine-request.png)

**Shelter request:** the form for shelter beds, with an option to be driven there.

![Shelter request](assets/screenshots/38-user-shelter-form.png)

**Transport request:** the form for a ride: number of passengers, pickup point and destination.

![Transport request](assets/screenshots/39-user-transport-form.png)

## 5. Profiles

**Person in need:** name, phone and address, and changing the password.

![Person in need's profile](assets/screenshots/40-user-profile.png)

**Volunteer:** the same, plus how much they can carry and their passenger seats.

![Volunteer's profile](assets/screenshots/41-volunteer-profile.png)

**Organisation:** the organisation's name, phone and depot address.

![Organisation's profile](assets/screenshots/42-org-profile.png)

## 6. Grafana

**Services:** every service up, plus traffic, errors, latency and JVM memory, CPU and threads for the Spring services, and the Go coordinator and storage nodes. (MongoDB shows "No data" because nothing exports its metrics in Kubernetes.)

![Services dashboard](assets/screenshots/50-grafana-services.png)

**Requests and matching:** requests by type, match attempts by outcome, retry and dead-letter queues, and time to match.

![Requests and matching dashboard](assets/screenshots/51-grafana-requests-and-matching.png)

**Storage tier:** the primary of each of the 3 shards, writable shards, node roles, and the coordinator's and storage nodes' operations and latency.

![Storage tier dashboard](assets/screenshots/52-grafana-storage-tier.png)

**Live updates and security:** open live-update streams, push fallbacks, RabbitMQ messages, failed logins and refused requests.

![Live updates and security dashboard](assets/screenshots/53-grafana-live-updates-and-security.png)

**Logs, request-service:** request-service's logs in Loki, filtered to real log levels, each line with its request ID.

![Request-service logs](assets/screenshots/54-grafana-logs-request-service.png)

**Logs, matching-service:** matching-service matching requests and re-queueing waiting ones when new supply arrives.

![Matching-service logs](assets/screenshots/55-grafana-logs-matching-service.png)

## 7. Prometheus

**Targets:** every scraped pod, RabbitMQ and its queues, all up.

![Targets](assets/screenshots/60-prometheus-targets.png)

**Alert rules:** the 13 alert rules in 4 groups (matching, security, services, storage), none firing.

![Alert rules](assets/screenshots/61-prometheus-alert-rules.png)

**Request rate by service:** HTTP requests per second for each Spring service over 30 minutes.

![Request rate by service](assets/screenshots/62-prometheus-request-rate-by-service.png)

**Match outcomes:** match attempts over time, split into matched and not matched.

![Match outcomes](assets/screenshots/63-prometheus-match-outcomes.png)

**Queue depth:** messages waiting in each RabbitMQ queue.

![Queue depth](assets/screenshots/64-prometheus-queue-depth.png)

**`up` table:** the `up` metric for every target, all 1.

![up table](assets/screenshots/65-prometheus-up-table.png)

**Shard primaries:** which storage node is the primary of each shard.

![Shard primaries](assets/screenshots/66-prometheus-shard-primaries.png)
