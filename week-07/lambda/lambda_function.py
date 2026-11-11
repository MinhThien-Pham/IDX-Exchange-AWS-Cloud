import json, boto3

dynamodb = boto3.resource('dynamodb')
table = dynamodb.Table('Properties')

def lambda_handler(event, context):
    listing_id = event['pathParameters']['id']
    resp = table.get_item(Key={'L_ListingID': listing_id})
    item = resp.get('Item')
    if not item:
        # same as PropertyLite's get_property route on EC2
        return {
            'statusCode': 404,
            'headers': {'Content-Type': 'application/json'},
            'body': json.dumps({'error': 'not found'})
        }
    return {
        'statusCode': 200,
        'headers': {'Content-Type': 'application/json'},
        'body': json.dumps(item)
    }
