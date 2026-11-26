import unittest
from unittest.mock import patch
from schemas import RouteRequest
from router import FixedRouter

class SetupTests(unittest.IsolatedAsyncioTestCase):
    def test_iso_normalization_and_conflict(self):
        x=RouteRequest(operation='calendar_meet',session_id='test',parameters={'title':'Test','start_time':'2026-11-28T17:30:00','end_time':'2026-11-28T18:00:00'})
        self.assertEqual(x.parameters.date_expression,'2026-11-28')
        self.assertEqual(x.parameters.start_time,'17:30')
        with self.assertRaises(ValueError):
            RouteRequest(operation='calendar_meet',session_id='test',parameters={'title':'Test','date_expression':'2026-11-29','start_time':'2026-11-28T17:30:00','end_time':'18:00'})
        with self.assertRaises(ValueError):
            RouteRequest(operation='drive_list',session_id='test',priority='critical')

    async def test_disabled_service_never_calls_downstream(self):
        with patch.dict('os.environ',{'ENABLED_SERVICES':'drive'}):
            r=FixedRouter()
            try:
                x=await r.route(RouteRequest(operation='gmail_read',session_id='test'))
                self.assertEqual(x.status,'blocked')
                self.assertEqual(x.error_code,'SERVICE_DISABLED')
            finally:
                await r.close()
