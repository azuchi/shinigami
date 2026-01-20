#!/bin/bash
#
# This script fetches a transaction hash using block height and transaction index
# Usage: ./get_tx_from_block.sh <block_height> <tx_index>

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <block_height> <tx_index>"
    echo "Example: $0 869322 1"
    exit 1
fi

BLOCK_HEIGHT=$1
TX_INDEX=$2

BLOCKSTREAM_API="https://blockstream.info/api"

# Get the block hash for the given height
BLOCK_HASH=$(curl -s "$BLOCKSTREAM_API/block-height/$BLOCK_HEIGHT")

if [ -z "$BLOCK_HASH" ] || [ "$BLOCK_HASH" = "Block not found" ]; then
    echo "Error: Could not fetch block hash for height $BLOCK_HEIGHT"
    exit 1
fi

# Get the transaction hash at the specified index
TX_HASH=$(curl -s "$BLOCKSTREAM_API/block/$BLOCK_HASH/txid/$TX_INDEX")

if [ -z "$TX_HASH" ] || [ "$TX_HASH" = "Transaction not found" ]; then
    echo "Error: Could not find transaction at index $TX_INDEX in block $BLOCK_HEIGHT"
    exit 1
fi

echo $TX_HASH