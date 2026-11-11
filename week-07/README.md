# Week 7 — Serverless & Event-Driven

This week I moved PropertyLite's `get_property` route off EC2 and onto API Gateway → Lambda → DynamoDB. Same lookup, same JSON, but no server running all the time. I also built an SQS queue with a dead-letter queue (DLQ).

## Files

| File | What it is |
|---|---|
| [lambda/lambda_function.py](lambda/lambda_function.py) | The `get-property` Lambda code (Python 3.12) |
| [curl-collection.sh](curl-collection.sh) | The curl requests I used to test the API |
| [billing-screenshot.png](billing-screenshot.png) | Billing after cleanup |
| [extras/](extras/) | Optional: the Lambda role's inline policy (`PropertiesReadOnly.json`) and the screenshots used below |

## Request path

```mermaid
flowchart LR
    C["curl / browser"] -->|"GET /properties/R100234 (HTTPS)"| A["API Gateway<br/>HTTP API: property-api<br/>route GET /properties/{id}"]
    A -->|"event with pathParameters.id = R100234"| L["Lambda: get-property<br/>Python 3.12"]
    L -->|"GetItem(L_ListingID = R100234)<br/>using role get-property-role"| D[("DynamoDB<br/>table: Properties")]
    D -->|item| L
    L -->|"statusCode 200 + JSON body"| A
    A -->|"HTTP 200 + listing JSON"| C
    L -.->|logs| W["CloudWatch Logs<br/>/aws/lambda/get-property"]
```

1. The client calls `https://<api-id>.execute-api.us-east-1.amazonaws.com/properties/R100234`.
2. API Gateway matches the route `GET /properties/{id}` and calls the Lambda. The `R100234` part arrives as `event['pathParameters']['id']`.
3. The Lambda does a `GetItem` on the `Properties` table using its execution role.
4. The Lambda returns the item as JSON. If there is no item, it returns 404 `{"error": "not found"}`, just like PropertyLite on EC2.

## Lab 7.1 — API Gateway → Lambda → DynamoDB

**Table:** I deleted the Week 4 `Properties` table, so I created it again (partition key `L_ListingID`, on-demand). The Week 4 RDS table is deleted too, so I loaded the 3 rows from PropertyLite's own `rets_property_sample.csv`. I didn't use the raw `.sql` dump. That way I can compare the result directly with the EC2 app from Week 3.

I stored every value as a **string**, the same way `csv.DictReader` reads them. This also avoids a bug in the handbook code: if a number is stored as a DynamoDB Number, boto3 returns it as a `Decimal`, and `json.dumps` crashes with `Object of type Decimal is not JSON serializable`.

**Code changes from the handbook:** I made only one small change. When the ID is not found, the function returns 404 `{"error": "not found"}` instead of 200 `{}`. That matches PropertyLite.

**Result:**

![curl responses](extras/curl-responses.png)

- `/properties/R100234` → 200 with the Sacramento listing. It has the same 7 fields and the same values as PropertyLite on EC2. Only the key order is different, because Flask sorts the keys.
- `/properties/NOPE` → 404 `{"error": "not found"}`
- `/properties` → API Gateway's own 404. No route exists for it, so the Lambda is never called.

**Why the role only reaches the `Properties` table:** the role has 2 policies:

- `AWSLambdaBasicExecutionRole`, so the function can write its logs to CloudWatch.
- `PropertiesReadOnly`, which allows a single action (`dynamodb:GetItem`) on a single resource (`arn:aws:dynamodb:us-east-1:<account-id>:table/Properties`).

Anything else is an implicit deny. That includes writing, deleting, scanning, other tables, S3, and so on. If someone found a bug in this function, the worst they could do is read listings, which the API already shows anyway. This is the same least-privilege idea as the S3 policy in Week 2.

## Debug Lab 7.3 — 500 Internal Server Error

![500 and AccessDeniedException in the logs](extras/debug-500-access-denied.png)

Before I attached `PropertiesReadOnly`, curl only showed `{"message":"Internal Server Error"}`. The real cause was in CloudWatch Logs (Lambda → Monitor → View CloudWatch logs): `AccessDeniedException ... not authorized to perform: dynamodb:GetItem`. Attaching the policy fixed it. It took a few minutes to start working, and it only worked after I updated the function's configuration so Lambda started a fresh environment.

## Lab 7.2 — SQS with a dead-letter queue

- `property-dlq`: a normal queue used as the DLQ.
- `property-queue`: its redrive policy points to `property-dlq` with `maxReceiveCount = 3`.

![SQS send, receive, and move to DLQ](extras/sqs-dlq.png)

`send-message` with `{"PropertyId":"P1002"}`, then `receive-message` returned the same JSON. ✅

If a message fails 3 times (it's received but never deleted), SQS moves it to `property-dlq`, so one bad message doesn't keep getting retried forever.

## Cleanup

Deleted the HTTP API, the Lambda function, its log group, the role (and its 2 policies), the `Properties` table, and both queues. Final check: 0 APIs, 0 Lambda functions, 0 tables, 0 queues, role `NoSuchEntity`.

![Billing](billing-screenshot.png)

Month-to-date cost is $0.00. Everything this week is pay-per-request, and these few test calls are covered by the free tier. Billing data can lag by up to a day, so I'll check it again next week.
