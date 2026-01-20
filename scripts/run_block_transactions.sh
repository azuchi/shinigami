#!/bin/bash
#
# This script fetches and runs a bitcoin transaction using Shinigami Script Engine.

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"
BASE_DIR=$SCRIPT_DIR/..

BLOCK=$1
echo "Running block $BLOCK"

OUTPUTS=$BASE_DIR/outputs/block-$BLOCK
mkdir -p $OUTPUTS

BLOCKSTREAM_API="https://blockstream.info/api"

# Fetch block hash
BLOCKHASH=$(curl -s "$BLOCKSTREAM_API/block-height/$BLOCK")

if [ -z "$BLOCKHASH" ] || [ "$BLOCKHASH" = "Block not found" ]; then
    echo "Error: Could not fetch block hash for height $BLOCK"
    exit 1
fi

# Fetch the block transaction list
TXIDS=$(curl -s "$BLOCKSTREAM_API/block/$BLOCKHASH/txids")

# Get total transaction count
TX_COUNT=$(echo $TXIDS | jq -r 'length')

# Loop through the transactions
FIRST_IDX=$2
if [ -z "$FIRST_IDX" ]; then
  FIRST_IDX=0
fi
LAST_IDX=$3
if [ -z "$LAST_IDX" ]; then
  LAST_IDX=$TX_COUNT
fi
IDX=$FIRST_IDX
while true; do
  TXID=$(echo $TXIDS | jq -r ".[$IDX]")
  if [ "$TXID" == "null" ]; then
    break
  fi
  OUTPUT_FILE=$OUTPUTS/tx-$IDX.txt
  rm -f $OUTPUT_FILE
  touch $OUTPUT_FILE
  echo "Running transaction $BLOCK::$IDX -  $TXID" >> $OUTPUT_FILE
  echo "" >> $OUTPUT_FILE
  if [ $IDX -eq 0 ]; then
    # TODO
    echo "Skipping coinbase transaction" >> $OUTPUT_FILE
    IDX=$((IDX+1))
    continue
  fi
  $SCRIPT_DIR/run_bitcoin_transaction.sh $TXID >> $OUTPUT_FILE
  IDX=$((IDX+1))
  if [ $IDX -ge $LAST_IDX ]; then
    break
  fi
done
echo "Done running block $BLOCK"
